@tool
extends EditorExportPlugin
## Inclui o AAR do plugin de vídeo no build Android (exige "Use Gradle Build").


func _get_name() -> String:
	return "CenariaVideo"


func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform is EditorExportPlatformAndroid


func _get_android_libraries(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
	return PackedStringArray(["res://addons/cenaria_video/bin/cenaria-video.aar"])
