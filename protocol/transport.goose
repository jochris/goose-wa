import std;
import os;
import base64;

namespace goose_wa;

// WebSocket transport to web.whatsapp.com over TLS, bound to OpenSSL.
// When https_proxy is set the TCP connection goes through an HTTP CONNECT
// tunnel first, which is how this server reaches the internet.

enum TransportState {
    Disconnected,
    Connecting,
    Connected,
    Closed,
}

extern "ssl" {
    fn TLS_client_method() -> u64;
    fn SSL_CTX_new(method: u64) -> u64;
    fn SSL_CTX_free(ctx: u64);
    fn SSL_CTX_set_default_verify_paths(ctx: u64) -> i32;
    fn SSL_CTX_set_verify(ctx: u64, mode: i32, callback: u64);
    fn SSL_new(ctx: u64) -> u64;
    fn SSL_free(ssl: u64);
    fn SSL_set_bio(ssl: u64, rbio: u64, wbio: u64);
    fn SSL_ctrl(ssl: u64, cmd: i32, larg: i64, parg: const u8&) -> i64;
    fn SSL_connect(ssl: u64) -> i32;
    fn SSL_read(ssl: u64, buf: u8&, num: i32) -> i32;
    fn SSL_write(ssl: u64, buf: const u8&, num: i32) -> i32;
    fn SSL_shutdown(ssl: u64) -> i32;
    fn SSL_get_verify_result(ssl: u64) -> i64;
    fn SSL_get_fd(ssl: u64) -> i32;
    fn SSL_pending(ssl: u64) -> i32;
    fn SSL_get_error(ssl: u64, ret: i32) -> i32;
    fn BIO_new_connect(name: const u8&) -> u64;
    fn BIO_read(bio: u64, buf: u8&, size: i32) -> i32;
    fn BIO_write(bio: u64, buf: const u8&, size: i32) -> i32;
    fn BIO_free(bio: u64) -> i32;
    fn BIO_ctrl(bio: u64, cmd: i32, larg: i64, parg: u64) -> i64;
}

extern "libc.so.6" {
    fn poll(fds: u8&, nfds: u64, timeout_ms: i32) -> i32;
}

root struct Transport {
    state:       TransportState = TransportState.Disconnected,
    ctx:         u64            = 0,
    ssl:         u64            = 0,
    fd:          i64            = -1,
    header_sent: bool           = false,
    incoming:    u8[>..]        = [],
    frame:       u8[>..]        = [],
    error:       u8[>..]        = [],
}

fn transport_set_error(transport: Transport&, message: u8[:]) {
    transport.error = [];
    transport.error.append(message);
}

fn find_bytes(haystack: const u8[:], needle: const u8[:]) -> i64 {
    if needle.len == 0 || haystack.len < needle.len { return -1; }
    for i in haystack.len - needle.len + 1 {
        var matched = true;
        for j in needle.len {
            if haystack[i + j] != needle[j] { matched = false; break; }
        }
        if matched { return i; }
    }
    return -1;
}

// Parse https_proxy / HTTPS_PROXY: http://[user:pass@]host:port
fn proxy_address() -> u8[>..], u8[>..], bool {
    var raw: u8[>..] = [];
    if !env("https_proxy", raw) {
        raw = [];
        if !env("HTTPS_PROXY", raw) { return [], [], false; }
    }
    var rest: u8[>..] = [];
    rest.append(raw);
    let scheme_end = find_bytes(rest, "://");
    if scheme_end >= 0 {
        var trimmed: u8[>..] = [];
        trimmed.append(rest[scheme_end + 3..]);
        rest = copy(trimmed);
    }
    var credentials: u8[>..] = [];
    let at = find_bytes(rest, "@");
    if at >= 0 {
        credentials.append(rest[..at]);
        var trimmed: u8[>..] = [];
        trimmed.append(rest[at + 1..]);
        rest = copy(trimmed);
    }
    let slash = find_bytes(rest, "/");
    if slash >= 0 {
        var trimmed: u8[>..] = [];
        trimmed.append(rest[..slash]);
        rest = copy(trimmed);
    }
    if rest.len == 0 { return [], [], false; }
    return rest, credentials, true;
}

fn bio_write_all(bio: u64, data: const u8[:]) -> bool {
    var sent: i64 = 0;
    while sent < data.len {
        var chunk: u8[>..] = [];
        chunk.append(data[sent..]);
        let written = BIO_write(bio, chunk[0], chunk.len as! i32);
        if written <= 0 { return false; }
        sent += written;
    }
    return true;
}

fn ssl_write_all(transport: Transport&, data: const u8[:]) -> bool {
    var sent: i64 = 0;
    while sent < data.len {
        var chunk: u8[>..] = [];
        chunk.append(data[sent..]);
        let written = SSL_write(transport.ssl, chunk[0], chunk.len as! i32);
        if written <= 0 { return false; }
        sent += written;
    }
    return true;
}

// Read once into out (appended). Returns bytes read, 0 on close, -1 error.
fn ssl_read_some(transport: Transport&, out: u8[>..]&) -> i64 {
    var buffer: u8[16384] = [0; 16384];
    let read = SSL_read(transport.ssl, buffer[0], 16384);
    if read > 0 { out.append(buffer[..read]); }
    return read as i64;
}

fn transport_connect(transport: Transport&, host: u8[:], path: u8[:])
    -> bool {
    transport.state = TransportState.Connecting;
    transport.header_sent = false;
    transport.incoming = [];
    transport.frame = [];
    let proxy_host, proxy_credentials, has_proxy = proxy_address();
    var connect_target: u8[>..] = [];
    if has_proxy {
        connect_target.append(proxy_host);
    } else {
        connect_target.append(host);
        connect_target.append(":443");
    }
    connect_target.push(0);
    let bio = BIO_new_connect(connect_target[0]);
    if bio == 0 {
        transport_set_error(transport, "BIO_new_connect failed");
        transport.state = TransportState.Closed;
        return false;
    }
    // BIO_C_DO_STATE_MACHINE = 101
    if BIO_ctrl(bio, 101, 0, 0) != 1 {
        transport_set_error(transport, "TCP connect failed");
        BIO_free(bio);
        transport.state = TransportState.Closed;
        return false;
    }
    if has_proxy {
        var request: u8[>..] = [];
        request.append("CONNECT ");
        request.append(host);
        request.append(":443 HTTP/1.1\r\nHost: ");
        request.append(host);
        request.append(":443\r\n");
        if proxy_credentials.len > 0 {
            var encoded: u8[>..] = [];
            base64::encode(encoded, proxy_credentials);
            request.append("Proxy-Authorization: Basic ");
            request.append(encoded);
            request.append("\r\n");
        }
        request.append("\r\n");
        if !bio_write_all(bio, request) {
            transport_set_error(transport, "proxy CONNECT write failed");
            BIO_free(bio);
            transport.state = TransportState.Closed;
            return false;
        }
        var response:   u8[>..] = [];
        var header_end: i64     = -1;
        while header_end < 0 && response.len < 65536 {
            var buffer: u8[4096] = [0; 4096];
            let read = BIO_read(bio, buffer[0], 4096);
            if read <= 0 { break; }
            response.append(buffer[..read]);
            header_end = find_bytes(response, "\r\n\r\n");
        }
        if header_end < 0 || find_bytes(response, " 200") < 0 {
            transport_set_error(transport, "proxy CONNECT refused");
            BIO_free(bio);
            transport.state = TransportState.Closed;
            return false;
        }
        if response.len != header_end + 4 {
            transport_set_error(transport, "proxy sent extra bytes");
            BIO_free(bio);
            transport.state = TransportState.Closed;
            return false;
        }
    }
    transport.ctx = SSL_CTX_new(TLS_client_method());
    if transport.ctx == 0 {
        transport_set_error(transport, "SSL_CTX_new failed");
        BIO_free(bio);
        transport.state = TransportState.Closed;
        return false;
    }
    SSL_CTX_set_default_verify_paths(transport.ctx);
    // SSL_VERIFY_PEER = 1
    SSL_CTX_set_verify(transport.ctx, 1, 0);
    transport.ssl = SSL_new(transport.ctx);
    if transport.ssl == 0 {
        transport_set_error(transport, "SSL_new failed");
        BIO_free(bio);
        transport.state = TransportState.Closed;
        return false;
    }
    SSL_set_bio(transport.ssl, bio, bio);
    transport.fd = SSL_get_fd(transport.ssl);
    var host_name: u8[>..] = [];
    host_name.append(host);
    host_name.push(0);
    // SSL_CTRL_SET_TLSEXT_HOSTNAME = 55, TLSEXT_NAMETYPE_host_name = 0
    SSL_ctrl(transport.ssl, 55, 0, host_name[0]);
    if SSL_connect(transport.ssl) != 1 {
        transport_set_error(transport, "TLS handshake failed");
        transport_close(transport);
        return false;
    }
    if SSL_get_verify_result(transport.ssl) != 0 {
        transport_set_error(transport, "TLS certificate verify failed");
        transport_close(transport);
        return false;
    }
    var key_bytes: u8[16] = [0; 16];
    if !random_bytes(key_bytes) {
        transport_set_error(transport, "random_bytes failed");
        transport_close(transport);
        return false;
    }
    var key_encoded: u8[>..] = [];
    base64::encode(key_encoded, key_bytes);
    var upgrade: u8[>..] = [];
    upgrade.append("GET ");
    upgrade.append(path);
    upgrade.append(" HTTP/1.1\r\nHost: ");
    upgrade.append(host);
    upgrade.append("\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n");
    upgrade.append("Sec-WebSocket-Key: ");
    upgrade.append(key_encoded);
    upgrade.append("\r\nSec-WebSocket-Version: 13\r\n");
    upgrade.append("Origin: https://web.whatsapp.com\r\n");
    upgrade.append("Cache-Control: no-cache\r\nPragma: no-cache\r\n\r\n");
    if !ssl_write_all(transport, upgrade) {
        transport_set_error(transport, "websocket upgrade write failed");
        transport_close(transport);
        return false;
    }
    var response:   u8[>..] = [];
    var header_end: i64     = -1;
    while header_end < 0 && response.len < 65536 {
        let read = ssl_read_some(transport, response);
        if read <= 0 { break; }
        header_end = find_bytes(response, "\r\n\r\n");
    }
    if header_end < 0 || find_bytes(response, " 101") < 0 {
        transport_set_error(transport, "websocket upgrade refused");
        transport_close(transport);
        return false;
    }
    if response.len > header_end + 4 {
        transport.incoming.append(response[header_end + 4..]);
    }
    transport.state = TransportState.Connected;
    return true;
}

fn transport_close(transport: Transport&) {
    if transport.ssl != 0 {
        SSL_shutdown(transport.ssl);
        SSL_free(transport.ssl);
        transport.ssl = 0;
    }
    if transport.ctx != 0 {
        SSL_CTX_free(transport.ctx);
        transport.ctx = 0;
    }
    transport.fd = -1;
    transport.state = TransportState.Closed;
}

// Send one WhatsApp frame: the WA header rides the first frame only,
// then a 3-byte big-endian length prefixes every payload. The whole
// thing is one masked binary WebSocket message.
fn transport_send_frame(transport: Transport&, payload: const u8[:]) -> bool {
    if transport.state != TransportState.Connected { return false; }
    var frame: u8[>..] = [];
    if !transport.header_sent {
        frame.append("WA");
        frame.push(6);
        frame.push(CODEC_DICT_VERSION);
        transport.header_sent = true;
    }
    frame.push((payload.len >> 16) as! u8);
    frame.push((payload.len >> 8) as! u8);
    frame.push(payload.len as! u8);
    frame.append(payload);
    var message: u8[>..] = [];
    message.push(130);
    if frame.len < 126 {
        message.push((128 | frame.len) as! u8);
    } else if frame.len < 65536 {
        message.push(254);
        message.push((frame.len >> 8) as! u8);
        message.push(frame.len as! u8);
    } else {
        message.push(255);
        for shift in 8 {
            message.push((frame.len >> (56 - shift * 8)) as! u8);
        }
    }
    var mask: u8[4] = [0; 4];
    if !random_bytes(mask) { return false; }
    message.append(mask);
    for i in frame.len {
        message.push(frame[i] ^ mask[i % 4]);
    }
    return ssl_write_all(transport, message);
}

// Wait until the socket is readable or the deadline (milliseconds since
// the epoch, -1 for no deadline) passes. Returns false on timeout.
fn transport_wait_readable(transport: Transport&, deadline_ms: i64) -> bool {
    if transport.ssl != 0 && SSL_pending(transport.ssl) > 0 { return true; }
    if transport.fd < 0 { return true; }
    loop {
        var timeout_ms: i32 = -1;
        if deadline_ms >= 0 {
            let remaining = deadline_ms - time_ns() / 1000000;
            if remaining <= 0 { return false; }
            timeout_ms = if remaining > 2147483647 { 2147483647 }
                         else { remaining as! i32 };
        }
        // struct pollfd { int fd; short events; short revents; }, POLLIN = 1.
        var pollfd: u8[8] = [0; 8];
        let fd = transport.fd;
        pollfd[0] = fd as! u8;
        pollfd[1] = (fd >> 8) as! u8;
        pollfd[2] = (fd >> 16) as! u8;
        pollfd[3] = (fd >> 24) as! u8;
        pollfd[4] = 1;
        let ready = poll(pollfd[0], 1, timeout_ms);
        if ready > 0 { return true; }
        if ready == 0 { return false; }
        if deadline_ms < 0 { return true; }
    }
}

// Extract one complete WhatsApp frame payload from the incoming buffer,
// reading more from the socket as needed. Ping frames are answered,
// close frames end the connection. Status: 1 frame, 0 timeout, -1 error.
// A negative timeout waits forever.
fn transport_read_frame_timeout(transport: Transport&, timeout_ms: i64)
    -> u8[>..], i64 {
    var deadline_ms: i64 = -1;
    if timeout_ms >= 0 { deadline_ms = time_ns() / 1000000 + timeout_ms; }
    loop {
        let payload, consumed, status =
            websocket_parse_message(transport.incoming);
        if status == 1 {
            var rest: u8[>..] = [];
            rest.append(transport.incoming[consumed..]);
            transport.incoming = copy(rest);
            transport.frame.append(payload);
            if transport.frame.len >= 3 {
                let wanted = ((transport.frame[0] as i64) << 16) |
                             ((transport.frame[1] as i64) << 8) |
                             (transport.frame[2] as i64);
                if transport.frame.len >= 3 + wanted {
                    var out: u8[>..] = [];
                    out.append(transport.frame[3..3 + wanted]);
                    var leftover: u8[>..] = [];
                    leftover.append(transport.frame[3 + wanted..]);
                    transport.frame = copy(leftover);
                    return out, 1;
                }
            }
            continue;
        }
        if status == 2 {
            var rest: u8[>..] = [];
            rest.append(transport.incoming[consumed..]);
            transport.incoming = copy(rest);
            websocket_send_control(transport, 138, payload);
            continue;
        }
        if status == 3 {
            transport_set_error(transport, "websocket closed by server");
            return [], -1;
        }
        if status < 0 {
            transport_set_error(transport, "websocket protocol error");
            return [], -1;
        }
        if !transport_wait_readable(transport, deadline_ms) {
            return [], 0;
        }
        let read = ssl_read_some(transport, transport.incoming);
        if read <= 0 {
            // SSL_ERROR_WANT_READ (2) / WANT_WRITE (3): partial TLS
            // record, wait for more instead of dropping the socket.
            let ssl_error = SSL_get_error(transport.ssl, read as! i32);
            if ssl_error == 2 || ssl_error == 3 { continue; }
            transport_set_error(transport, "socket read failed");
            return [], -1;
        }
    }
}

fn transport_read_frame(transport: Transport&) -> u8[>..], bool {
    let frame, status = transport_read_frame_timeout(transport, -1);
    return frame, status == 1;
}

fn websocket_send_control(transport: Transport&, opcode: u8,
                          payload: const u8[:]) -> bool {
    var message: u8[>..] = [];
    message.push(opcode);
    message.push((128 | payload.len) as! u8);
    var mask: u8[4] = [0; 4];
    if !random_bytes(mask) { return false; }
    message.append(mask);
    for i in payload.len {
        message.push(payload[i] ^ mask[i % 4]);
    }
    return ssl_write_all(transport, message);
}

// Parse one websocket message. Status: 1 binary/text, 2 ping/pong,
// 3 close, 0 need more bytes, -1 protocol error.
fn websocket_parse_message(data: const u8[:]) -> u8[>..], i64, i64 {
    var payload: u8[>..] = [];
    if data.len < 2 { return payload, 0, 0; }
    let opcode = data[0] & 15;
    let masked = (data[1] & 128) != 0;
    var length = (data[1] & 127) as i64;
    var cursor: i64 = 2;
    if length == 126 {
        if data.len < cursor + 2 { return payload, 0, 0; }
        length = ((data[cursor] as i64) << 8) | (data[cursor + 1] as i64);
        cursor += 2;
    } else if length == 127 {
        if data.len < cursor + 8 { return payload, 0, 0; }
        length = 0;
        for i in 8 {
            length = (length << 8) | (data[cursor + i] as i64);
        }
        cursor += 8;
    }
    if length < 0 || length > 16777216 { return payload, 0, -1; }
    var mask: u8[4] = [0; 4];
    if masked {
        if data.len < cursor + 4 { return payload, 0, 0; }
        for i in 4 { mask[i] = data[cursor + i]; }
        cursor += 4;
    }
    if data.len < cursor + length { return payload, 0, 0; }
    for i in length {
        var byte = data[cursor + i];
        if masked { byte = byte ^ mask[i % 4]; }
        payload.push(byte);
    }
    let consumed = cursor + length;
    if opcode == 9 || opcode == 10 { return payload, consumed, 2; }
    if opcode == 8 { return payload, consumed, 3; }
    if opcode == 1 || opcode == 2 || opcode == 0 {
        return payload, consumed, 1;
    }
    return payload, 0, -1;
}
