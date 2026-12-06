@tool
extends EditorPlugin
## Export glue for the Google Play Billing Android plugin 2.0.0
## (github.com/godot-sdk-integrations/godot-google-play-billing, MIT, see LICENSE).
## The .aar files are NOT in git: CI downloads them into bin/ for the
## "Android Play" (gradle) export. Without them this plugin adds nothing, so the
## plain debug APK keeps building and the game falls back to its debug test unlock.
## Unlike upstream it adds no autoload: scripts/core/store.gd talks to the
## "GodotGooglePlayBilling" JNI singleton directly.

var export_plugin: BillingExport


func _enter_tree() -> void:
	export_plugin = BillingExport.new()
	add_export_plugin(export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(export_plugin)
	export_plugin = null


class BillingExport extends EditorExportPlugin:
	const NAME := "GodotGooglePlayBilling"
	const DEP := "com.android.billingclient:billing-ktx:7.1.1"

	func _aar(debug: bool) -> String:
		var kind := "debug" if debug else "release"
		return NAME + "/bin/" + kind + "/" + NAME + "-" + kind + ".aar"

	func _have(debug: bool) -> bool:
		return FileAccess.file_exists("res://addons/" + _aar(debug))

	func _supports_platform(platform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(platform, debug) -> PackedStringArray:
		return PackedStringArray([_aar(debug)]) if _have(debug) else PackedStringArray()

	func _get_android_dependencies(platform, debug) -> PackedStringArray:
		return PackedStringArray([DEP]) if _have(debug) else PackedStringArray()

	func _get_name() -> String:
		return NAME
