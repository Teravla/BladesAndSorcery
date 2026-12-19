extends RefCounted


static func load_xml(path: String) -> Variant:
	var parser := XMLParser.new()
	var error := parser.open(path)
	if error != OK:
		push_error("Impossible d'ouvrir le modèle XML : %s" % path)
		return {}
	while parser.read() == OK:
		if parser.get_node_type() == XMLParser.NODE_ELEMENT:
			return _read_value(parser)
	return {}


static func load_directory(path: String) -> Dictionary:
	var directory := DirAccess.open(path)
	if directory == null:
		push_error("Impossible d'ouvrir la catégorie XML : %s" % path)
		return {}
	var result := {}
	var files := directory.get_files()
	files.sort()
	for file in files:
		if file.get_extension().to_lower() == "xml":
			result[file.get_basename()] = load_xml(path.path_join(file))
	return result


static func load_items(path: String) -> Dictionary:
	var parser := XMLParser.new()
	if parser.open(path) != OK:
		push_error("Impossible d'ouvrir le catalogue XML : %s" % path)
		return {}
	var result := {}
	while parser.read() == OK:
		if parser.get_node_type() != XMLParser.NODE_ELEMENT or parser.get_node_name() != "Item":
			continue
		var id := parser.get_named_attribute_value("id")
		while parser.read() == OK:
			if parser.get_node_type() == XMLParser.NODE_ELEMENT and parser.get_node_name() == "object":
				result[id] = _read_value(parser)
				break
	return result


static func _read_value(parser: XMLParser) -> Variant:
	var name := parser.get_node_name()
	match name:
		"object":
			var result := {}
			while parser.read() == OK:
				if parser.get_node_type() == XMLParser.NODE_ELEMENT_END and parser.get_node_name() == name:
					return result
				if parser.get_node_type() == XMLParser.NODE_ELEMENT and parser.get_node_name() == "entry":
					var key := parser.get_named_attribute_value("key")
					result[key] = _read_child_value(parser)
			return result
		"array":
			var result: Array = []
			while parser.read() == OK:
				if parser.get_node_type() == XMLParser.NODE_ELEMENT_END and parser.get_node_name() == name:
					return result
				if parser.get_node_type() == XMLParser.NODE_ELEMENT and parser.get_node_name() == "item":
					result.append(_read_child_value(parser))
			return result
		"value":
			return _read_scalar(parser)
	return null


static func _read_child_value(parser: XMLParser) -> Variant:
	while parser.read() == OK:
		if parser.get_node_type() == XMLParser.NODE_ELEMENT:
			return _read_value(parser)
		if parser.get_node_type() == XMLParser.NODE_ELEMENT_END and parser.get_node_name() in ["entry", "item"]:
			return null
	return null


static func _read_scalar(parser: XMLParser) -> Variant:
	var value_type := parser.get_named_attribute_value("type")
	var text := ""
	if not parser.is_empty():
		while parser.read() == OK:
			if parser.get_node_type() == XMLParser.NODE_TEXT:
				text += parser.get_node_data()
			elif parser.get_node_type() == XMLParser.NODE_ELEMENT_END and parser.get_node_name() == "value":
				break
	match value_type:
		"string":
			return text
		"int":
			return text.to_int()
		"float":
			return text.to_float()
		"bool":
			return text == "true"
		"null":
			return null
	return text
