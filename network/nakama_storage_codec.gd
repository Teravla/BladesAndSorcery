extends RefCounted


static func decode_storage_value(value: Variant) -> Variant:
	if value is not String:
		return value
	return JSON.parse_string(value)
