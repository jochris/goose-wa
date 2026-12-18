import base64;
import os;
import std;

namespace goose_wa;

extern "ssl" {
    fn https_TLS_client_method() -> u64 = "TLS_client_method";
    fn https_SSL_CTX_new(method: u64) -> u64 = "SSL_CTX_new";
    fn https_SSL_CTX_free(ctx: u64) = "SSL_CTX_free";
    fn https_SSL_CTX_set_default_verify_paths(ctx: u64) -> i32
        = "SSL_CTX_set_default_verify_paths";
    fn https_SSL_CTX_set_verify(ctx: u64, mode: i32, callback: u64)
        = "SSL_CTX_set_verify";
    fn https_SSL_new(ctx: u64) -> u64 = "SSL_new";
    fn https_SSL_free(ssl: u64) = "SSL_free";
    fn https_SSL_set_bio(ssl: u64, rbio: u64, wbio: u64) = "SSL_set_bio";
    fn https_SSL_ctrl(ssl: u64, cmd: i32, larg: i64, parg: const u8&)
        -> i64 = "SSL_ctrl";
    fn https_SSL_connect(ssl: u64) -> i32 = "SSL_connect";
    fn https_SSL_read(ssl: u64, buf: u8&, num: i32) -> i32 = "SSL_read";
    fn https_SSL_write(ssl: u64, buf: const u8&, num: i32) -> i32
        = "SSL_write";
    fn https_SSL_shutdown(ssl: u64) -> i32 = "SSL_shutdown";
    fn https_SSL_get_verify_result(ssl: u64) -> i64
        = "SSL_get_verify_result";
    fn https_BIO_new_connect(name: const u8&) -> u64 = "BIO_new_connect";
    fn https_BIO_read(bio: u64, buf: u8&, size: i32) -> i32 = "BIO_read";
    fn https_BIO_write(bio: u64, buf: const u8&, size: i32) -> i32
        = "BIO_write";
    fn https_BIO_free(bio: u64) -> i32 = "BIO_free";
    fn https_BIO_ctrl(bio: u64, cmd: i32, larg: i64, parg: u64) -> i64
        = "BIO_ctrl";
}

root struct HttpsConnection {
    ctx:   u64     = 0,
    ssl:   u64     = 0,
    error: u8[>..] = [],
}

struct HttpResponse {
    status: i64,
    body:   u8[>..],
}

fn https_set_error(connection: HttpsConnection&, message: u8[:]) {
    connection.error = [];
    connection.error.append(message);
}

fn https_close(connection: HttpsConnection&) {
    if connection.ssl != 0 {
        https_SSL_shutdown(connection.ssl);
        https_SSL_free(connection.ssl);
        connection.ssl = 0;
    }
    if connection.ctx != 0 {
        https_SSL_CTX_free(connection.ctx);
        connection.ctx = 0;
    }
}

fn https_bio_write_all(bio: u64, data: const u8[:]) -> bool {
    var sent: i64 = 0;
    while sent < data.len {
        var chunk: u8[>..] = [];
        chunk.append(data[sent..]);
        let written = https_BIO_write(bio, chunk[0], chunk.len as! i32);
        if written <= 0 { return false; }
        sent += written;
    }
    return true;
}

fn https_write_all(connection: HttpsConnection&, data: const u8[:])
    -> bool {
    var sent: i64 = 0;
    while sent < data.len {
        var chunk: u8[>..] = [];
        chunk.append(data[sent..]);
        let written =
            https_SSL_write(connection.ssl, chunk[0], chunk.len as! i32);
        if written <= 0 { return false; }
        sent += written;
    }
    return true;
}

fn https_connect(connection: HttpsConnection&, host: u8[:]) -> bool {
    connection.error = [];
    let proxy_host, proxy_credentials, has_proxy = proxy_address();
    var connect_target: u8[>..] = [];
    if has_proxy {
        connect_target.append(proxy_host);
    } else {
        connect_target.append(host);
        connect_target.append(":443");
    }
    connect_target.push(0);
    let bio = https_BIO_new_connect(connect_target[0]);
    if bio == 0 {
        https_set_error(connection, "media TCP connect setup failed");
        return false;
    }
    if https_BIO_ctrl(bio, 101, 0, 0) != 1 {
        https_set_error(connection, "media TCP connect failed");
        https_BIO_free(bio);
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
        if !https_bio_write_all(bio, request) {
            https_set_error(connection, "media proxy CONNECT write failed");
            https_BIO_free(bio);
            return false;
        }
        var response:   u8[>..] = [];
        var header_end: i64     = -1;
        while header_end < 0 && response.len < 65536 {
            var buffer: u8[4096] = [0; 4096];
            let read = https_BIO_read(bio, buffer[0], 4096);
            if read <= 0 { break; }
            response.append(buffer[..read]);
            header_end = find_bytes(response, "\r\n\r\n");
        }
        if header_end < 0 || find_bytes(response, " 200") < 0 ||
           response.len != header_end + 4 {
            https_set_error(connection, "media proxy CONNECT refused");
            https_BIO_free(bio);
            return false;
        }
    }
    connection.ctx = https_SSL_CTX_new(https_TLS_client_method());
    if connection.ctx == 0 {
        https_set_error(connection, "media TLS context failed");
        https_BIO_free(bio);
        return false;
    }
    https_SSL_CTX_set_default_verify_paths(connection.ctx);
    https_SSL_CTX_set_verify(connection.ctx, 1, 0);
    connection.ssl = https_SSL_new(connection.ctx);
    if connection.ssl == 0 {
        https_set_error(connection, "media TLS setup failed");
        https_BIO_free(bio);
        https_close(connection);
        return false;
    }
    https_SSL_set_bio(connection.ssl, bio, bio);
    var host_name: u8[>..] = [];
    host_name.append(host);
    host_name.push(0);
    https_SSL_ctrl(connection.ssl, 55, 0, host_name[0]);
    if https_SSL_connect(connection.ssl) != 1 {
        https_set_error(connection, "media TLS handshake failed");
        https_close(connection);
        return false;
    }
    if https_SSL_get_verify_result(connection.ssl) != 0 {
        https_set_error(connection, "media TLS certificate verify failed");
        https_close(connection);
        return false;
    }
    return true;
}

fn http_header_value(headers: u8[:], wanted: u8[:]) -> u8[>..], bool {
    var cursor: i64 = 0;
    while cursor < headers.len {
        var line_end = cursor;
        while line_end < headers.len && headers[line_end] != '\n' {
            line_end += 1;
        }
        var line: u8[>..] = [];
        line.append(headers[cursor..line_end]);
        if line.len > 0 && line[line.len - 1] == '\r' {
            var trimmed: u8[>..] = [];
            trimmed.append(line[..line.len - 1]);
            line = copy(trimmed);
        }
        let colon = find_bytes(line, ":");
        if colon > 0 {
            var name: u8[>..] = [];
            for i in colon {
                var byte = line[i];
                if byte >= 'A' && byte <= 'Z' { byte += 32; }
                name.push(byte);
            }
            if name == wanted {
                var start = colon + 1;
                while start < line.len &&
                      (line[start] == ' ' || line[start] == '\t') {
                    start += 1;
                }
                var value: u8[>..] = [];
                value.append(line[start..]);
                return value, true;
            }
        }
        cursor = line_end + 1;
    }
    return [], false;
}

fn http_parse_status(headers: u8[:]) -> i64, bool {
    let space = find_bytes(headers, " ");
    if space < 0 || space + 4 > headers.len { return 0, false; }
    let parsed, parsed_ok = parse_int(headers[space + 1..space + 4]);
    return parsed, parsed_ok;
}

fn http_decode_chunked(data: u8[:]) -> u8[>..], bool {
    var out:    u8[>..] = [];
    var cursor: i64     = 0;
    loop {
        var line_end = cursor;
        while line_end + 1 < data.len &&
              !(data[line_end] == '\r' && data[line_end + 1] == '\n') {
            line_end += 1;
        }
        if line_end + 1 >= data.len { return out, false; }
        var size:   i64 = 0;
        var digits: i64 = 0;
        for i in cursor..line_end {
            let byte = data[i];
            if byte == ';' { break; }
            var digit: i64 = -1;
            if byte >= '0' && byte <= '9' { digit = (byte - '0') as i64; }
            if byte >= 'a' && byte <= 'f' { digit = (byte - 'a' + 10) as i64; }
            if byte >= 'A' && byte <= 'F' { digit = (byte - 'A' + 10) as i64; }
            if digit < 0 { return out, false; }
            size = size * 16 + digit;
            digits += 1;
            if size > 67108864 { return out, false; }
        }
        if digits == 0 { return out, false; }
        cursor = line_end + 2;
        if size == 0 { return out, true; }
        if cursor + size + 2 > data.len { return out, false; }
        out.append(data[cursor..cursor + size]);
        cursor += size;
        if data[cursor] != '\r' || data[cursor + 1] != '\n' {
            return out, false;
        }
        cursor += 2;
    }
}

fn https_request(host: u8[:], method: u8[:], path: u8[:],
                 body: const u8[:], content_type: u8[:])
    -> HttpResponse, u8[>..], bool {
    var response = HttpResponse { status: 0, body: [] };
    var connection = HttpsConnection {};
    if !https_connect(connection, host) {
        return response, copy(connection.error), false;
    }
    var request: u8[>..] = [];
    request.append(method);
    request.push(' ');
    request.append(path);
    request.append(" HTTP/1.1\r\nHost: ");
    request.append(host);
    request.append("\r\nOrigin: https://web.whatsapp.com\r\n");
    request.append("Referer: https://web.whatsapp.com/\r\n");
    request.append("User-Agent: Mozilla/5.0\r\n");
    if body.len > 0 || method == "POST" {
        request.append("Content-Length: ");
        format(request, body.len);
        request.append("\r\n");
    }
    if content_type.len > 0 {
        request.append("Content-Type: ");
        request.append(content_type);
        request.append("\r\n");
    }
    request.append("Connection: close\r\n\r\n");
    if !https_write_all(connection, request) ||
       (body.len > 0 && !https_write_all(connection, body)) {
        https_set_error(connection, "media HTTP write failed");
        https_close(connection);
        return response, copy(connection.error), false;
    }
    var raw: u8[>..] = [];
    loop {
        var buffer: u8[16384] = [0; 16384];
        let read = https_SSL_read(connection.ssl, buffer[0], 16384);
        if read <= 0 { break; }
        raw.append(buffer[..read]);
        if raw.len > 67108864 {
            https_set_error(connection, "media HTTP response too large");
            https_close(connection);
            return response, copy(connection.error), false;
        }
    }
    https_close(connection);
    let header_end = find_bytes(raw, "\r\n\r\n");
    if header_end < 0 {
        return response, "media HTTP response has no headers", false;
    }
    let headers = raw[..header_end];
    let status, status_ok = http_parse_status(headers);
    if !status_ok {
        return response, "media HTTP response has no status", false;
    }
    response.status = status;
    var payload: u8[>..] = [];
    payload.append(raw[header_end + 4..]);
    let encoding, encoding_ok =
        http_header_value(headers, "transfer-encoding");
    if encoding_ok && find_bytes(encoding, "chunked") >= 0 {
        let decoded, decoded_ok = http_decode_chunked(payload);
        if !decoded_ok {
            return response, "media HTTP chunked body is invalid", false;
        }
        response.body = copy(decoded);
        return response, [], true;
    }
    let length_text, length_ok = http_header_value(headers, "content-length");
    if length_ok {
        let length, parsed_ok = parse_int(length_text);
        if !parsed_ok || length < 0 || length > payload.len {
            return response, "media HTTP body is truncated", false;
        }
        response.body.append(payload[..length]);
        return response, [], true;
    }
    response.body = copy(payload);
    return response, [], true;
}
