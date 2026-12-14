extends Node
## Autoload "Store": the Full Pilot one-time purchase through Google Play Billing.
##
## On Android builds made with the GodotGooglePlayBilling plugin (the Play Store release AAB,
## see .github/workflows/skycadet-android.yml) it talks to the plugin's JNI singleton:
## connect -> load the price -> buy -> acknowledge -> unlock. At every start it asks Google
## Play which purchases the player owns, so the unlock comes back after a reinstall and a
## refunded purchase is taken away again.
##
## Without the plugin (desktop, the debug APK, the tests) there is no shop: debug builds offer
## "Unlock for testing" instead.
##
## Google Play Console setup: create a one-time product (managed product) with the id
## PRODUCT_ID below and activate it.

signal changed            # owned / price / busy state changed: redraw the shop
signal message(text: String)

const PRODUCT_ID := "full_pilot_2"
const PLUGIN := "GodotGooglePlayBilling"
const RC_OK := 0
const USER_CANCELED := 1
const ITEM_ALREADY_OWNED := 7
const PURCHASED := 1      # Purchase.PurchaseState.PURCHASED
const PENDING := 2

var _play: Object = null  # the plugin's JNISingleton, or null
var connected := false
var price_text := ""      # "$4.99" from Google Play once loaded
var busy := false         # a purchase is in progress
var status := ""          # last message for the shop page
var _restoring := false


func _ready() -> void:
	if Engine.has_singleton(PLUGIN):
		_play = Engine.get_singleton(PLUGIN)
		_play.initPlugin()
		_play.connect("connected", _on_connected)
		_play.connect("disconnected", func(): connected = false; changed.emit())
		_play.connect("connect_error", func(code: int, msg: String): _say("Google Play is not available right now (%d)." % code); print("Billing connect error ", code, " ", msg))
		_play.connect("query_product_details_response", _on_product_details)
		_play.connect("query_purchases_response", _on_purchases.bind(true))
		_play.connect("on_purchase_updated", _on_purchases.bind(false))
		_play.connect("acknowledge_purchase_response", func(r: Dictionary): print("Billing acknowledge ", r.get("response_code", -1)))
		_play.startConnection()


## Google Play billing is present in this build.
var has_play: bool:
	get: return _play != null


## A test unlock is allowed (debug builds without Google Play, never in the Play release).
var can_test_unlock: bool:
	get: return _play == null and OS.is_debug_build()


func buy() -> void:
	if GameState.full_pilot:
		_say("Full Pilot is already unlocked - thank you!")
		return
	if _play == null:
		if can_test_unlock:
			GameState.set_full_pilot(true)
			_say("Unlocked for testing (debug build). The Play Store version takes a real payment.")
		else:
			_say("Purchases work in the Google Play Store version of SkyCadet.")
		changed.emit()
		return
	if not connected:
		_say("Connecting to Google Play... try again in a moment.")
		_play.startConnection()
		return
	if price_text == "":
		_play.queryProductDetails(PackedStringArray([PRODUCT_ID]), "inapp")
		_say("Loading the price from Google Play... try again in a moment.")
		return
	var r: Dictionary = _play.purchase(PRODUCT_ID, false)
	if int(r.get("response_code", -1)) != RC_OK:
		_say("Could not open Google Play (%s)." % str(r.get("debug_message", r.get("response_code", "?"))))
		return
	busy = true
	changed.emit()


func restore() -> void:
	if _play == null:
		_say("Restore works in the Google Play Store version." if not GameState.full_pilot else "Full Pilot is unlocked on this device.")
		return
	if not connected:
		_play.startConnection()
		_say("Connecting to Google Play...")
		return
	_say("Checking your purchases...")
	_restoring = true
	_play.queryPurchases("inapp")


func _on_connected() -> void:
	connected = true
	_play.queryProductDetails(PackedStringArray([PRODUCT_ID]), "inapp")
	_play.queryPurchases("inapp")
	changed.emit()


func _on_product_details(r: Dictionary) -> void:
	if int(r.get("response_code", -1)) != RC_OK:
		print("Billing product details failed ", r)
		return
	for d in r.get("result_array", []):
		if str(d.get("product_id", "")) == PRODUCT_ID:
			var offer = d.get("one_time_purchase_offer_details")
			if offer is Dictionary:
				price_text = str(offer.get("formatted_price", ""))
	changed.emit()


## Purchases from a restore / the start-up check (from_query) or from a purchase just made.
func _on_purchases(r: Dictionary, from_query: bool) -> void:
	busy = false
	var code := int(r.get("response_code", -1))
	if code == USER_CANCELED:
		_say("Purchase cancelled.")
		changed.emit()
		return
	if code == ITEM_ALREADY_OWNED:
		_play.queryPurchases("inapp")
		return
	if code != RC_OK:
		_say("Google Play could not finish (%d). Nothing was charged." % code if not from_query else "Could not check purchases (%d)." % code)
		changed.emit()
		return
	var owned := false
	for p in r.get("result_array", []):
		if not Array(p.get("product_ids", [])).has(PRODUCT_ID):
			continue
		var st := int(p.get("purchase_state", 0))
		if st == PURCHASED:
			owned = true
			if not bool(p.get("is_acknowledged", false)):
				_play.acknowledgePurchase(str(p.get("purchase_token", "")))   # or Google refunds it after 3 days
		elif st == PENDING:
			_say("Payment pending - Full Pilot unlocks as soon as Google Play confirms it.")
	if owned:
		if not GameState.full_pilot:
			_say("Thank you! Full Pilot is unlocked - every lesson, flight, challenge and plane.")
		GameState.set_full_pilot(true)
	elif from_query:
		# Google Play answered and does not list it (refunded, or never bought on this account).
		GameState.set_full_pilot(false)
		if _restoring:
			_say("No Full Pilot purchase found on this Google account.")
	if from_query:
		_restoring = false
	changed.emit()


func _say(t: String) -> void:
	status = t
	message.emit(t)
	changed.emit()
