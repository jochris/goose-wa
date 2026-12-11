namespace goose_wa;

enum StoreKind {
    Memory,
    File,
}

struct DeviceStore {
    kind: StoreKind,
    path: u8[..512],
}

fn memory_device_store() -> DeviceStore {
    return DeviceStore { kind: StoreKind.Memory, path: "" };
}

fn file_device_store(path: u8[:]) -> DeviceStore {
    return DeviceStore { kind: StoreKind.File, path: path };
}
