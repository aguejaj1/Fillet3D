extends SceneTree
## Compare les scénarios A, B et C sans affichage (mêmes paramètres, plusieurs graines).
## godot --headless --path . --script res://tests/run_headless.gd -- [jours] [nb_graines] [modele]
## modele : « classique » (défaut : celui des résultats publiés dans docs/) ou « realiste » (celui du jeu).

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var days: int = int(args[0]) if args.size() > 0 else 60
	var seeds: int = int(args[1]) if args.size() > 1 else 3
	var model: String = args[2] if args.size() > 2 else "classique"
	if not model in ["realiste", "classique"]:
		push_error("Modèle inconnu : " + model + " (realiste ou classique)")
		quit(1)
		return
	print("Modèle de pêche : ", model)
	for code in ["A", "B", "C"]:
		var finals: Array[String] = []
		for s in seeds:
			var sim := Simulation.new()
			root.add_child(sim)
			sim.params["write_logs"] = false
			sim.params["seed"] = 42 + s
			sim.params["realistic_fishing"] = model == "realiste"
			sim.apply_scenario(code)
			sim.reset()
			while sim.time_days < days:
				sim.advance(0.02)
			var last: Dictionary = sim.day_stats[-1]
			finals.append("%d%% %s coop=%d%% respect=%s prélevé=%d statut=%s" % [
				int(sim.lake.ratio() * 100), sim.eco_state(), int(sim.cooperation() * 100),
				("%d%%" % int(float(last["respect"]) * 100)) if float(last["respect"]) >= 0 else "—",
				int(sim.total_harvest), sim.tracker.global_status])
			sim.queue_free()
			await process_frame
		print("Scénario ", code, " (", days, " jours)")
		for l in finals:
			print("   ", l)
	quit()
