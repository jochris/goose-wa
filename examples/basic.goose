import goose_wa from "../";

fn main() {
    let client = goose_wa::new_client(goose_wa::ClientOptions {});
    print("connection state: ", client.connection_state());
}
