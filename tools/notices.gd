extends SceneTree
## Keep the bundled authors, component attributions and license bodies from the build engine.
func _initialize() -> void:
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	if not file:
		quit(1)
		return
	file.store_line(Engine.get_license_text())
	file.store_line(JSON.stringify(Engine.get_copyright_info(), "  "))
	var licenses := Engine.get_license_info()
	for key in licenses:
		file.store_line("\n%s\n%s" % [key, licenses[key]])
	file.close()
	quit()
