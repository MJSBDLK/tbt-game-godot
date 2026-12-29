## GUT pre-run hook (see .gutconfig.json). The suite runs every exchange
## through the in-place MapPresenter by default: the combat scene is real
## seconds of wipes and clip frames per exchange, and most tests are about
## logic, not presentation. Tests that WANT the scene set
## Settings.battle_animations themselves (test_scene_presenter.gd) and
## restore it in after_each.
extends GutHookScript


func run() -> void:
	Settings.battle_animations = Settings.BattleAnimations.MAP
	# RELAXED (the player default) stretches every seam of every exchange to
	# 0.8 s; the suite asserts beat order and the FAST timings. Pacing tests
	# flip it on for themselves.
	Settings.battle_pacing = Settings.BattlePacing.FAST
	# Off whatever the working tree says: with step pauses on, every scene test
	# waits forever for a press. The step-pause test flips it on for itself.
	DebugConfig.combat_scene_step_pauses = false
	# Headless, Godot sleeps 6.9 ms after every frame it can't draw. The sweeps
	# wait out thousands of frames.
	OS.low_processor_usage_mode_sleep_usec = 1
	# The tutor stops the game to speak. Her own tests turn her on.
	Settings.tutor_enabled = false
