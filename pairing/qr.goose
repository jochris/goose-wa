import base64;

namespace goose_wa;

struct PairQrRef {
    ref: u8[..256],
}

root struct PairQrState {
    refs:   PairQrRef[>..] = [],
    index:  i64            = 0,
    active: bool           = false,
}

fn pair_qr_payload(device: DeviceIdentity, ref: u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(ref);
    out.push(',');
    var noise_pub: u8[>..] = [];
    base64::encode(noise_pub, device.noise.pub);
    out.append(noise_pub);
    out.push(',');
    var identity_pub: u8[>..] = [];
    base64::encode(identity_pub, device.identity.pub);
    out.append(identity_pub);
    out.push(',');
    var adv_secret: u8[>..] = [];
    base64::encode(adv_secret, device.adv_secret);
    out.append(adv_secret);
    return out;
}

fn pair_qr_ref_count(tree: BinaryNodeTree&) -> i64 {
    let pair_device = signal::node_child(tree, 0, "pair-device");
    if pair_device < 0 { return 0; }
    var count: i64 = 0;
    for child in signal::node_children(tree, pair_device) {
        if signal::node_tag(tree, child) == "ref" { count += 1; }
    }
    return count;
}

fn pair_qr_ref_at(tree: BinaryNodeTree&, wanted: i64) -> u8[>..], bool {
    if wanted < 0 { return [], false; }
    let pair_device = signal::node_child(tree, 0, "pair-device");
    if pair_device < 0 { return [], false; }
    var index: i64 = 0;
    for child in signal::node_children(tree, pair_device) {
        if signal::node_tag(tree, child) != "ref" { continue; }
        if index == wanted {
            let ref, ref_ok = signal::node_content(tree, child);
            if !ref_ok || ref.len == 0 || ref.len > 256 {
                return [], false;
            }
            return ref, true;
        }
        index += 1;
    }
    return [], false;
}

fn pair_qr_capture(qr: PairQrState&, tree: BinaryNodeTree&) -> bool {
    let count = pair_qr_ref_count(tree);
    if count == 0 { return false; }
    var refs: PairQrRef[>..] = [];
    for i in count {
        let ref, ref_ok = pair_qr_ref_at(tree, i);
        if !ref_ok { return false; }
        refs.push(PairQrRef { ref: ref });
    }
    qr.refs = copy(refs);
    qr.index = 0;
    qr.active = true;
    return true;
}

fn pair_qr_current(qr: PairQrState&, device: DeviceIdentity)
    -> u8[>..], bool {
    if !qr.active || qr.index < 0 || qr.index >= qr.refs.len {
        return [], false;
    }
    return pair_qr_payload(device, qr.refs[qr.index].ref), true;
}

fn pair_qr_advance(qr: PairQrState&) -> bool {
    if !qr.active { return false; }
    if qr.index + 1 >= qr.refs.len {
        qr.active = false;
        return false;
    }
    qr.index += 1;
    return true;
}

fn pair_qr_remaining(qr: PairQrState&) -> i64 {
    if !qr.active || qr.index >= qr.refs.len { return 0; }
    return qr.refs.len - qr.index;
}

fn pair_qr_reset(qr: PairQrState&) {
    qr.refs = [];
    qr.index = 0;
    qr.active = false;
}
