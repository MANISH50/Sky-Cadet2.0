class_name PackJob
## Forked from RotorCadet (MANISH50/Helicopter-Stimulator) scripts/core/pack_job.gd.
extends RefCounted
## One HTTP(S) download, polled every frame (never blocks the game): follows redirects,
## resumes a partial file with an HTTP Range request, hashes with SHA-256 as it writes,
## and retries a dropped connection (up to RETRIES times, resuming where it stopped).

const MAX_REDIRECTS := 6
const RETRIES := 3
const READ_PER_POLL := 4 * 1024 * 1024

var id := ""
var title := ""
var variant := ""
var version := 0
var url := ""
var path := ""                # final file (a ".part" file is written first)
var expect_bytes := 0
var expect_sha := ""
var to_memory := false
var body := PackedByteArray()

var done_bytes := 0
var total := 0
var finished := false
var error := ""

var _client := HTTPClient.new()
var _phase := ""              # connecting, requesting, body
var _host := ""
var _port := 443
var _tls := true
var _req := ""
var _redirects := 0
var _retries := RETRIES
var _file: FileAccess
var _hash: HashingContext
var _resume_from := 0


func start(p_url: String) -> void:
	url = p_url
	_client.read_chunk_size = 256 * 1024
	_open(url)


func close() -> void:
	if _file:
		_file.close()
		_file = null
	_client.close()


func _fail(msg: String) -> void:
	close()
	error = msg
	finished = true


func _open(u: String) -> void:
	var tls := u.begins_with("https://")
	var rest := u.substr(8 if tls else 7)
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.substr(0, slash)
	_req = "/" if slash < 0 else rest.substr(slash)
	var port := 443 if tls else 80
	_host = hostport
	if hostport.contains(":"):
		_host = hostport.get_slice(":", 0)
		port = int(hostport.get_slice(":", 1))
	_tls = tls
	_port = port
	_client.close()
	# Test hooks: a proxy and an extra certificate authority (used only on build machines).
	var proxy := OS.get_environment("SC2_HTTPS_PROXY")
	if proxy != "" and tls:
		_client.set_https_proxy(proxy.get_slice(":", 0), int(proxy.get_slice(":", 1)))
	var opts: TLSOptions = null
	if tls:
		var ca_file := OS.get_environment("SC2_CA_FILE")
		if ca_file != "":
			var ca := X509Certificate.new()
			if ca.load(ca_file) == OK:
				opts = TLSOptions.client(ca)
		if opts == null:
			opts = TLSOptions.client()
	var err := _client.connect_to_host(("https://" if tls else "http://") + _host, port, opts)
	if err != OK:
		_fail("Can't reach the download server.")
		return
	_phase = "connecting"


func _send() -> void:
	var headers := PackedStringArray(["User-Agent: SkyCadet2-packs/1", "Accept: */*"])
	_resume_from = 0
	if not to_memory and FileAccess.file_exists(path + ".part"):
		var f := FileAccess.open(path + ".part", FileAccess.READ)
		if f:
			_resume_from = f.get_length()
			f.close()
	if expect_bytes > 0 and _resume_from >= expect_bytes:
		_resume_from = 0
		DirAccess.remove_absolute(path + ".part")
	if _resume_from > 0:
		headers.append("Range: bytes=%d-" % _resume_from)
	var err := _client.request(HTTPClient.METHOD_GET, _req, headers)
	if err != OK:
		_retry_or_fail("The download could not start.")
		return
	_phase = "requesting"


func _retry_or_fail(msg: String) -> void:
	if _retries > 0:
		_retries -= 1
		_redirects = 0
		close()
		_open(url)
	else:
		_fail(msg)


func poll() -> void:
	if finished:
		return
	_client.poll()
	var st := _client.get_status()
	match _phase:
		"connecting":
			if st == HTTPClient.STATUS_CONNECTED:
				_send()
			elif st in [HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_CANT_CONNECT,
					HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR, HTTPClient.STATUS_DISCONNECTED]:
				_retry_or_fail("Can't reach the download server. Check the internet connection.")
		"requesting":
			if st == HTTPClient.STATUS_REQUESTING:
				return
			if st != HTTPClient.STATUS_BODY and st != HTTPClient.STATUS_CONNECTED:
				_retry_or_fail("The connection dropped.")
				return
			_on_response()
		"body":
			_read_body(st)


func _on_response() -> void:
	var code := _client.get_response_code()
	var hdr := _client.get_response_headers_as_dictionary()
	if code in [301, 302, 303, 307, 308]:
		var loc := ""
		for k in hdr:
			if str(k).to_lower() == "location":
				loc = str(hdr[k])
		_redirects += 1
		if loc == "" or _redirects > MAX_REDIRECTS:
			_fail("The download server sent a bad redirect.")
			return
		if loc.begins_with("/"):
			# Same server: keep the scheme and any port that is not the default one.
			var default_port := 443 if _tls else 80
			loc = ("https://" if _tls else "http://") + _host + ("" if _port == default_port else ":%d" % _port) + loc
		elif not (loc.begins_with("https://") or loc.begins_with("http://")):
			_fail("The download server sent a bad redirect.")
			return
		_open(loc)
		return
	if code == 416 and _resume_from > 0:
		# The partial file does not fit the server's file any more: start again.
		DirAccess.remove_absolute(path + ".part")
		_open(url)
		return
	if code != 200 and code != 206:
		_fail("The download server answered %d." % code)
		return
	total = _client.get_response_body_length()
	if to_memory:
		body = PackedByteArray()
		done_bytes = 0
	else:
		_hash = HashingContext.new()
		_hash.start(HashingContext.HASH_SHA256)
		if code == 206 and _resume_from > 0:
			# Hash what is already on the phone, then append.
			var old := FileAccess.open(path + ".part", FileAccess.READ)
			while old and old.get_position() < old.get_length():
				_hash.update(old.get_buffer(1024 * 1024))
			if old:
				old.close()
			_file = FileAccess.open(path + ".part", FileAccess.READ_WRITE)
			_file.seek_end()
			done_bytes = _resume_from
			if total >= 0:
				total += _resume_from
		else:
			_file = FileAccess.open(path + ".part", FileAccess.WRITE)
			done_bytes = 0
		if _file == null:
			_fail("The phone's storage could not be written.")
			return
	_phase = "body"


func _read_body(st: int) -> void:
	var got := 0
	while st == HTTPClient.STATUS_BODY and got < READ_PER_POLL:
		var chunk := _client.read_response_body_chunk()
		if chunk.is_empty():
			break
		got += chunk.size()
		done_bytes += chunk.size()
		if to_memory:
			body.append_array(chunk)
		else:
			_file.store_buffer(chunk)
			_hash.update(chunk)
		_client.poll()
		st = _client.get_status()
	if st == HTTPClient.STATUS_BODY:
		return
	var want := total if total >= 0 else expect_bytes
	if st != HTTPClient.STATUS_CONNECTED and want > 0 and done_bytes < want:
		# Dropped mid-way: keep the partial file and resume once.
		if _file:
			_file.close()
			_file = null
		_retry_or_fail("The connection dropped. Try again to continue the download.")
		return
	_complete()


func _complete() -> void:
	_client.close()
	if to_memory:
		finished = true
		return
	_file.close()
	_file = null
	if expect_bytes > 0 and done_bytes != expect_bytes:
		DirAccess.remove_absolute(path + ".part")
		_fail("The download was incomplete. Please try again.")
		return
	var sha := _hash.finish().hex_encode()
	if expect_sha != "" and sha != expect_sha:
		DirAccess.remove_absolute(path + ".part")
		_fail("The downloaded file was damaged. Please try again.")
		return
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if DirAccess.rename_absolute(path + ".part", path) != OK:
		_fail("The phone's storage could not be written.")
		return
	finished = true
