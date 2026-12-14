class_name HttpTestServer
## Forked from RotorCadet (MANISH50/Helicopter-Stimulator) tests/http_test_server.gd.
extends RefCounted
## A tiny HTTP/1.1 file server on 127.0.0.1 for the pack download tests. It is polled from
## the test loop (no threads) and closes each connection after one answer.
##
## Routes (the query string is ignored):
##   /<name>           the file, with "Range: bytes=N-" answered as 206 Partial Content
##   /drop/<name>      the first request is cut off half-way; later ones are served normally
##   /redirect/<name>  302 to /<name> (a relative Location)
##   /away/<name>      302 to http://127.0.0.1:<port>/<name> (an absolute Location)
##   /bad/<name>       the file with one byte changed (same length)
##   anything else     404

var port := 0
var files := {}               # name -> PackedByteArray
var requests: Array = []      # one entry per request: {path, range}
var _server := TCPServer.new()
var _conns: Array = []
var _dropped := {}


func start() -> bool:
	for p in range(18750, 18850):
		if _server.listen(p, "127.0.0.1") == OK:
			port = p
			return true
	return false


func url(path: String) -> String:
	return "http://127.0.0.1:%d%s" % [port, path]


func stop() -> void:
	for c in _conns:
		(c.peer as StreamPeerTCP).disconnect_from_host()
	_conns.clear()
	_server.stop()


func poll() -> void:
	while _server.is_connection_available():
		var peer := _server.take_connection()
		_conns.append({"peer": peer, "in": PackedByteArray(), "out": PackedByteArray(),
			"sent": 0, "cut": -1, "answered": false})
	for c in _conns.duplicate():
		var peer: StreamPeerTCP = c.peer
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_conns.erase(c)
			continue
		var avail := peer.get_available_bytes()
		if avail > 0:
			var got: Array = peer.get_partial_data(avail)
			if int(got[0]) == OK:
				# Packed arrays are copied on write: append to a local copy, then store it.
				var buf: PackedByteArray = c["in"]
				buf.append_array(got[1])
				c["in"] = buf
		if not c.answered:
			var txt: String = (c["in"] as PackedByteArray).get_string_from_ascii()
			var end := txt.find("\r\n\r\n")
			if end >= 0:
				c.answered = true
				_answer(c, txt.substr(0, end))
		if not c.answered:
			continue
		var out: PackedByteArray = c.out
		var limit: int = out.size() if int(c.cut) < 0 else int(c.cut)
		var sent: int = c.sent
		if sent < limit:
			var res: Array = peer.put_partial_data(out.slice(sent, mini(sent + 65536, limit)))
			if int(res[0]) == OK:
				c.sent = sent + int(res[1])
		if int(c.sent) >= limit:
			peer.disconnect_from_host()
			_conns.erase(c)


func _answer(c: Dictionary, head: String) -> void:
	var lines := head.split("\r\n")
	var parts := lines[0].split(" ")
	var path := parts[1] if parts.size() > 1 else "/"
	path = path.get_slice("?", 0)
	var range_from := -1
	for i in range(1, lines.size()):
		var l := lines[i]
		if l.to_lower().begins_with("range:"):
			var v := l.substr(6).strip_edges()
			if v.begins_with("bytes="):
				range_from = int(v.substr(6).get_slice("-", 0))
	requests.append({"path": path, "range": range_from})
	var route := ""
	var name := path.substr(1)
	if path.count("/") >= 2:
		route = path.get_slice("/", 1)
		name = path.substr(route.length() + 2)
	match route:
		"redirect":
			c.out = _head("302 Found", 0, ["Location: /" + name])
			return
		"away":
			c.out = _head("302 Found", 0, ["Location: " + url("/" + name)])
			return
		"", "drop", "bad":
			pass
		_:
			c.out = _head("404 Not Found", 0)
			return
	if not files.has(name):
		c.out = _head("404 Not Found", 0)
		return
	var data: PackedByteArray = files[name]
	if route == "bad":
		data = data.duplicate()
		data[data.size() / 2] = data[data.size() / 2] ^ 0x5A
	var body := data
	var status := "200 OK"
	var extra: Array = []
	if range_from >= 0:
		if range_from >= data.size():
			c.out = _head("416 Range Not Satisfiable", 0, ["Content-Range: bytes */%d" % data.size()])
			return
		body = data.slice(range_from)
		status = "206 Partial Content"
		extra.append("Content-Range: bytes %d-%d/%d" % [range_from, data.size() - 1, data.size()])
	var out := _head(status, body.size(), extra)
	out.append_array(body)
	c.out = out
	if route == "drop" and not _dropped.has(name):
		_dropped[name] = true
		c.cut = out.size() - body.size() + body.size() / 2


func _head(status: String, length: int, extra: Array = []) -> PackedByteArray:
	var h := "HTTP/1.1 %s\r\nContent-Length: %d\r\nContent-Type: application/octet-stream\r\nConnection: close\r\n" % [status, length]
	for e in extra:
		h += str(e) + "\r\n"
	return (h + "\r\n").to_ascii_buffer()
