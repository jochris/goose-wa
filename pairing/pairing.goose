namespace goose_wa;

enum PairClientType {
    Chrome,
    Edge,
    Firefox,
    Safari,
    Desktop,
}

struct PairPhoneRequest {
    phone: u8[..32],
    show_push_notification: bool,
    client_type: PairClientType,
    display_name: u8[..64],
}

struct PairPhoneResult {
    code: u8[..9],
    linked: bool,
}

fn pair_phone_request(phone: u8[:], show_push_notification: bool = true,
                      display_name: u8[:] = "Browser (Linux)") -> PairPhoneRequest {
    return PairPhoneRequest {
        phone: phone,
        show_push_notification: show_push_notification,
        client_type: PairClientType.Chrome,
        display_name: display_name,
    };
}
