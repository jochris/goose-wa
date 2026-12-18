namespace goose_wa;

// Binary nodes can arrive zlib-compressed (flag bit 1 in the first
// frame byte), usually large history-sync notifications. Bound to
// libz through an extern block, like the crypto seams.

extern "z" {
    fn uncompress(dest: u8&, dest_len: u64&, src: const u8&,
                  src_len: u64) -> i32;
}

fn zlib_inflate(data: u8[:]) -> u8[>..], bool {
    var capacity: i64 = 65536;
    for attempt in 8 {
        var out: u8[>..] = [];
        var zeros: u8[1024] = [0; 1024];
        while out.len < capacity { out.append(zeros); }
        var dest_len: u64 = capacity as u64;
        let result = uncompress(out[0], dest_len, data[0],
                                data.len as u64);
        if result == 0 {
            var trimmed: u8[>..] = [];
            trimmed.append(out[..dest_len as i64]);
            return trimmed, true;
        }
        if result != -5 { return [], false; } // Z_BUF_ERROR: grow.
        capacity *= 4;
    }
    return [], false;
}
