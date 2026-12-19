import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    let client = goose_wa::new_client(goose_wa::ClientOptions {});
    print("connection state: ", client.connection_state());
}
