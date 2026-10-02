## Scratch paths for tests and capture scripts: under $TMPDIR when set, else /tmp.
static func path(name: String) -> String:
	var root := OS.get_environment("TMPDIR")
	if root.is_empty():
		root = "/tmp"
	return root.path_join(name)
