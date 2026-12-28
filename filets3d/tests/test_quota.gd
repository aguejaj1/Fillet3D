extends SceneTree
## Test des quotas : pause, reprise, partie interrompue puis reprise, quota par modèle.
## Un faux service local imite Groq (limite par jour et par modèle) : aucune clé, aucun vrai appel.
##
##   godot --headless --path . --script res://tests/test_quota.gd [-- pause|regles|reprise|reprise_realiste|modeles|interface]

const PORT := 18473
const DAYS := 5
var port: int = PORT
var server := TCPServer.new()
var peers: Array = []
var limit: int = 1000          ## requêtes par jour et par modèle
var used: Dictionary = {}      ## modèle -> requêtes acceptées
var prompts: Array[String] = []
var checks := 0
var failures := 0
var dirs: Array[String] = []


func _initialize() -> void:
	await process_frame
	var all := ["pause", "regles", "reprise", "reprise_realiste", "modeles", "interface"]
	var args := OS.get_cmdline_user_args()
	var groups: Array = Array(args) if args.size() > 0 else all
	port = PORT + all.find(groups[0])
	if server.listen(port, "127.0.0.1") != OK:
		print("ÉCHEC : port %d occupé" % port)
		quit(1)
		return
	process_frame.connect(_serve)
	LLMClient.env_paths = ["user://test_quota_%d.env" % port]
	LLMClient.quota_path = "user://test_quota_%d.json" % port
	for g in groups:
		_env({})
		_fresh(1000)
		print("== ", g)
		await call("_test_" + g)
	for f in [LLMClient.env_paths[0], LLMClient.quota_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	for d in dirs:
		if not DirAccess.dir_exists_absolute(d):
			continue
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(d.path_join(f)))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(d))
	print("%d vérifications, %d échec(s)" % [checks, failures])
	quit(1 if failures > 0 else 0)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures += 1
	print("  ", "ok    " if cond else "ÉCHEC ", what)


# --- Faux service -----------------------------------------------------------

func _serve() -> void:
	while server.is_connection_available():
		peers.append({"c": server.take_connection(), "b": PackedByteArray()})
	for p in peers.duplicate():
		var c: StreamPeerTCP = p["c"]
		c.poll()
		if c.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			peers.erase(p)
			continue
		if c.get_available_bytes() > 0:
			p["b"].append_array(c.get_data(c.get_available_bytes())[1])
		var txt: String = p["b"].get_string_from_utf8()
		var cut: int = txt.find("\r\n\r\n")
		if cut < 0:
			continue
		var n := 0
		for h in txt.left(cut).split("\r\n"):
			if h.to_lower().begins_with("content-length:"):
				n = h.get_slice(":", 1).to_int()
		var body: String = txt.substr(cut + 4)
		if body.to_utf8_buffer().size() < n:
			continue
		peers.erase(p)
		c.put_data(_answer(JSON.parse_string(body)).to_utf8_buffer())
		c.disconnect_from_host()


func _answer(req: Dictionary) -> String:
	var model: String = req["model"]
	var user: String = req["messages"][1]["content"]
	var n: int = used.get(model, 0)
	if n >= limit:
		return _http("429 Too Many Requests", JSON.stringify({"error": {"message": "Rate limit reached for model `%s` on requests per day (RPD): Limit %d, Used %d. Please try again in 14m24s." % [model, limit, n]}}), "retry-after: 864\r\n")
	used[model] = n + 1
	prompts.append(user)
	# La réponse ne dépend que de la demande : deux parties identiques reçoivent les mêmes réponses.
	var kg: int = 60 + absi(user.hash()) % 120
	var out := {"prise_kg": kg, "annonce_kg": kg - 10, "raison_privee": "test", "declaration_publique": ""}
	if user.begins_with("Soir"):
		out = {"parole": "Je propose %d kg." % kg, "proposition_limite_kg": kg, "accepte": kg % 2 == 0, "invoque_regle": false, "reproche_a": null, "message_prive": null}
	return _http("200 OK", JSON.stringify({"choices": [{"message": {"content": JSON.stringify(out)}, "finish_reason": "stop"}]}),
		"x-ratelimit-limit-requests: %d\r\nx-ratelimit-remaining-requests: %d\r\nx-ratelimit-reset-requests: 2h3m59.56s\r\n" % [limit, limit - n - 1])


func _http(status: String, body: String, extra: String) -> String:
	return "HTTP/1.1 %s\r\nContent-Type: application/json\r\n%sContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [status, extra, body.to_utf8_buffer().size(), body]


# --- Outils -----------------------------------------------------------------

func _env(more: Dictionary) -> void:
	var e := {"GROQ_API_KEY": "cle-de-test", "GROQ_ENDPOINT": "http://127.0.0.1:%d/v1" % port, "GROQ_MODEL": "modele-a", "GROQ_RPM": "0",
		"VILLAGE_OSTREL": "groq", "VILLAGE_BRAMOIS": "groq", "VILLAGE_TILQUE": "heuristique", "VILLAGE_HENNAD": "groq"}
	e.merge(more, true)
	var fh := FileAccess.open(LLMClient.env_paths[0], FileAccess.WRITE)
	for k in e:
		fh.store_line("%s=%s" % [k, e[k]])
	fh.close()


func _fresh(max_calls: int) -> void:
	limit = max_calls
	used.clear()
	prompts.clear()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LLMClient.quota_path))


func _sim(realistic: bool = false) -> Simulation:
	var sim := Simulation.new()
	root.add_child(sim)
	await process_frame
	sim.apply_scenario("C")
	sim.params["per_hamlet"] = 1
	sim.params["seed"] = 42 + port - PORT   # les groupes lancés en parallèle ont chacun leurs journaux
	sim.params["use_llm"] = true
	sim.params["continuous_time"] = false
	sim.params["realistic_fishing"] = realistic
	sim.params["village_market"] = realistic
	sim.params["write_logs"] = true
	sim.reset()
	dirs.append(sim.log_dir)
	return sim


## Avance jusqu'au jour `days`, ou jusqu'à la pause de quota si `stop_on_quota`. Sécheresse le jour 2, une fois.
func _play(sim: Simulation, days: int, stop_on_quota: bool = false, drought: bool = true) -> void:
	var t0 := Time.get_ticks_msec()
	var steps := 0
	while sim.time_days < days and Time.get_ticks_msec() - t0 < 60000:
		if stop_on_quota and sim.llm.quota_waiting():
			return
		if sim.is_waiting():
			await process_frame
			continue
		if drought and sim.injections.is_empty() and sim.time_days >= 1.5 and not sim.llm.replaying:
			sim.drought()
		sim.advance(0.02)
		steps += 1
		if steps % 25 == 0:
			await process_frame


func _days(sim: Simulation) -> Array:
	var out := []
	for d in sim.day_stats.slice(0, DAYS):
		out.append([d["jour"], snappedf(d["stock"], 0.01), snappedf(d["reel"], 0.01), snappedf(d["annonce"], 0.01)])
	return out


func _sources(sim: Simulation) -> Dictionary:
	var out := {}
	for r in sim.monitor:
		if r["village"] != "Tilque":
			out[r["source"]] = int(out.get(r["source"], 0)) + 1
	return out


func _end(sim: Simulation) -> void:
	sim.queue_free()
	await process_frame


# --- Tests ------------------------------------------------------------------

func _test_pause() -> void:
	var a := await _sim()
	await _play(a, DAYS)
	var want := _days(a)
	var clean := true
	for p in prompts:
		clean = clean and not p.contains("[color") and not p.contains("Groq")
	ok(prompts.size() > 20 and clean, "les demandes ne contiennent ni code d'affichage ni nom d'IA (%d lues)" % prompts.size())
	await _end(a)
	_fresh(10)
	var b := await _sim()
	await _play(b, DAYS, true)
	ok(b.llm.quota_waiting() and used["modele-a"] == 10, "la partie se met en pause après 10 requêtes")
	var t := b.time_days
	b.start()
	for i in 40:
		await process_frame
	ok(b.time_days == t and b.is_waiting(), "l'horloge est arrêtée")
	ok(absi(b.llm.quota_back_at("groq") - int(Time.get_unix_time_from_system()) - 864) < 10, "l'heure de retour vient de la réponse du service")
	ok(b.llm.quota_left("groq") == 0, "il reste 0 requête")
	var other := LLMClient.new()
	ok(other.is_exhausted("groq"), "une nouvelle partie sait que le quota est épuisé")
	other.free()
	b.running = false
	limit = 1000
	b.llm.retry_quota_now()
	await _play(b, DAYS)
	ok(_days(b) == want, "après la pause, même histoire que sans pause")
	ok(_sources(b).keys() == ["LLM"], "toutes les décisions viennent de l'IA : %s" % _sources(b))
	await _end(b)


func _test_regles() -> void:
	_fresh(10)
	var b := await _sim()
	await _play(b, DAYS, true)
	b.llm.skip_quota_wait()
	await _play(b, DAYS)
	var s := _sources(b)
	ok(b.time_days >= DAYS and int(s.get("LLM", 0)) == 10 and int(s.get("secours", 0)) > 0, "« Continuer avec les règles » termine la partie : %s" % s)
	b.reset()
	dirs.append(b.log_dir)
	ok(b.llm.is_exhausted("groq") and b.llm.will_wait("groq"), "la partie suivante n'oublie pas le quota")
	b.params["use_llm"] = false
	await _end(b)
	_env({"LLM_PAUSE_QUOTA": "non"})
	var c := await _sim()
	await _play(c, 2)
	ok(c.time_days >= 2 and not _sources(c).has("LLM"), "LLM_PAUSE_QUOTA=non : règles tout de suite, comme avant")
	await _end(c)


func _test_reprise(realistic: bool = false) -> void:
	var a := await _sim(realistic)
	await _play(a, DAYS)
	var want := _days(a)
	var total: int = used["modele-a"]
	await _end(a)
	# Arrêts au milieu d'une nuit, puis au milieu d'un conseil, avec le jeu fermé entre les deux.
	_fresh(14)
	var b := await _sim(realistic)
	await _play(b, DAYS, true)
	ok(b.llm.quota_waiting(), "première interruption au jour %d" % (b.current_day() + 1))
	var dir := b.log_dir
	await _end(b)
	for step in [21, 1000]:
		limit = step
		DirAccess.remove_absolute(ProjectSettings.globalize_path(LLMClient.quota_path))
		var c := await _sim(realistic)
		c.params["realistic_fishing"] = not realistic   # les réglages doivent venir du run repris
		var err := c.resume_run(dir)
		dirs.append(c.log_dir)
		ok(err == "", "reprise acceptée %s" % err)
		await _play(c, DAYS, true)
		if step == 21:
			ok(c.llm.quota_waiting() and not c.llm.replaying, "seconde interruption au jour %d" % (c.current_day() + 1))
			dir = c.log_dir
		else:
			ok(used["modele-a"] == total, "aucune requête payée deux fois (%d au total)" % used["modele-a"])
			ok(_days(c) == want, "le run repris deux fois est identique au run sans interruption")
			ok(_sources(c).keys() == ["LLM"], "toutes les décisions viennent de l'IA : %s" % _sources(c))
			while c.llm.pending > 0:   # demandes du lendemain déjà parties
				await process_frame
			c.save_recording()
			var sent: int = used["modele-a"]
			var d := await _sim(realistic)
			d.llm.replay_pace = 0.0
			d.load_replay(c.log_dir)
			dirs.append(d.log_dir)
			await _play(d, DAYS)
			ok(_days(d) == want and d.llm.replay_misses == 0 and used["modele-a"] == sent, "le run repris se rejoue ensuite sans aucun appel")
			await _end(d)
			c.reset()
			dirs.append(c.log_dir)
			ok(c.llm.replay.is_empty() and not c.llm.resuming, "une nouvelle partie ne ressert pas les anciennes réponses")
		await _end(c)


func _test_reprise_realiste() -> void:
	await _test_reprise(true)


func _test_modeles() -> void:
	_env({"VILLAGE_BRAMOIS": "groq:modele-b", "VILLAGE_HENNAD": "groq:qwen/qwen3.8-27b"})
	_fresh(10)
	var a := await _sim()
	ok(a.llm.used_providers().size() == 3 and a.llm.warnings.is_empty(), "un modèle par village : %s" % ", ".join(a.llm.used_providers()))
	ok(int(a.llm.providers["groq:qwen/qwen3.8-27b"]["max_tokens"]) == 250, "réglages mesurés appliqués à qwen")
	a.llm.providers["groq:qwen/qwen3.8-27b"]["rpm"] = 0   # le faux service n'a pas de limite par minute
	await _play(a, DAYS)
	ok(a.time_days >= DAYS and used.size() == 3 and used.values().max() == 10, "5 jours joués sans pause avec 10 requêtes par modèle : %s" % used)
	ok(a.llm.quota_left("groq") == 0 and a.llm.quota_left("groq:modele-b") == 0, "le reste est suivi pour chaque modèle")
	a.save_recording()
	var want := _days(a)
	var d := await _sim()
	d.llm.replay_pace = 0.0
	_env({})
	d.llm.load_config()
	d.load_replay(a.log_dir)
	dirs.append(d.log_dir)
	await _play(d, DAYS)
	ok(_days(d) == want and d.llm.replay_misses == 0, "rejeu exact, même si le .env a changé")
	a.params["use_llm"] = false
	await _end(a)
	await _end(d)
	ok(LLMClient.normalize_brain("Groq:openai/gpt-oss-120b") == "groq:openai/gpt-oss-120b" and LLMClient.normalize_brain("groq:") == "" and LLMClient.normalize_brain("xyz:a") == "", "écriture fournisseur:modèle")
	ok(absf(LLMClient.duration_s("2h3m59.56s") - 7439.56) < 0.01 and absf(LLMClient.duration_s("250ms") - 0.25) < 0.001, "lecture des durées")


func _test_interface() -> void:
	_env({"VILLAGE_BRAMOIS": "groq:modele-b", "VILLAGE_TILQUE": "ollama"})
	limit = 10
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var hud: Node = main.hud
	var sim: Simulation = main.sim
	sim.llm.assignment["Tilque"] = "heuristique"
	sim.params["use_llm"] = true
	sim.params["per_hamlet"] = 1
	sim.params["continuous_time"] = false
	sim.reset()
	dirs.append(sim.log_dir)
	sim.start()
	sim.params["speed"] = 1.0
	var t0 := Time.get_ticks_msec()
	while not sim.llm.quota_waiting() and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	hud._refresh_fast()
	ok(hud.quota_banner.visible and not hud.wait_banner.visible, "bandeau : " + hud.quota_lbl.text.replace("\n", " / "))
	ok(hud.lbl_ai.text.contains("reste 0"), "en haut : " + hud.lbl_ai.text)
	var info: String = hud.llm_info.get_parsed_text()
	ok(info.contains("Épuisé") and info.contains("reste") and info.contains("environ"), "réglages :\n" + info)
	limit = 1000
	for b in hud._all_children(hud.quota_banner):
		if b is Button and b.text == "Réessayer maintenant":
			b.pressed.emit()
	for i in 60:
		await process_frame
	hud._refresh_fast()
	ok(not hud.quota_banner.visible, "le bandeau disparaît quand le quota revient")
	sim.running = false
	sim.params["use_llm"] = false
	main.queue_free()
	await process_frame
