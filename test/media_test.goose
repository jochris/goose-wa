import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    var png: u8[>..] = [];
    let png_header: u8[24] = [
        137, 'P', 'N', 'G', 13, 10, 26, 10, 0, 0, 0, 13,
        'I', 'H', 'D', 'R', 0, 0, 1, 64, 0, 0, 0, 200,
    ];
    png.append(png_header);
    for i in 100 { png.push((i * 7) as! u8); }
    let width, height, mimetype, image_ok =
        goose_wa::image_dimensions(png);
    assert(image_ok);
    assert(width == 320);
    assert(height == 200);
    assert(mimetype == "image/png");

    var media_key: u8[>..] = [];
    for i in 32 { media_key.push((i + 3) as! u8); }
    let encrypted, file_sha256, file_enc_sha256, encrypt_ok =
        goose_wa::encrypt_image_media(png, media_key);
    assert(encrypt_ok);
    assert(file_sha256.len == 32);
    assert(file_enc_sha256.len == 32);
    assert(encrypted.len > png.len);
    let decrypted, decrypt_ok = goose_wa::decrypt_image_media(
        encrypted, media_key, file_sha256, file_enc_sha256);
    assert(decrypt_ok);
    assert(decrypted == png);

    var tampered: u8[>..] = [];
    tampered.append(encrypted);
    tampered[0] = tampered[0] ^ 1;
    let _, tamper_ok = goose_wa::decrypt_image_media(
        tampered, media_key, file_sha256, file_enc_sha256);
    assert(!tamper_ok);

    var uploaded = goose_wa::UploadedImage {
        url:             "", direct_path: "", media_key: "", file_sha256: "",
        file_enc_sha256: "", file_length: png.len, mimetype: "",
        width:           width, height: height,
    };
    uploaded.url = "https://mmg.whatsapp.net/example";
    uploaded.direct_path = "/v/t62.7118-24/example?ccb=11-4";
    uploaded.media_key = media_key;
    uploaded.file_sha256 = file_sha256;
    uploaded.file_enc_sha256 = file_enc_sha256;
    uploaded.mimetype = mimetype;
    let message = goose_wa::wa_image_message_bytes(
        uploaded, "halo gambar");
    var image = goose_wa::ImageInfo {};
    assert(goose_wa::parse_image_info(message, image));
    assert(image.url == uploaded.url);
    assert(image.direct_path == uploaded.direct_path);
    assert(image.mimetype == "image/png");
    assert(image.caption == "halo gambar");
    assert(image.media_key == media_key);
    assert(image.file_sha256 == file_sha256);
    assert(image.file_enc_sha256 == file_enc_sha256);
    assert(image.file_length == png.len);
    assert(image.width == 320);
    assert(image.height == 200);

    let direct_path, json_ok = goose_wa::json_string_field(
        "{\"url\":\"https:\\/\\/mmg.whatsapp.net\\/x\",\"direct_path\":\"\\/v\\/t62\\/x?ccb=11-4\"}",
        "direct_path");
    assert(json_ok);
    assert(direct_path == "/v/t62/x?ccb=11-4");

    let chunked, chunked_ok = goose_wa::http_decode_chunked(
        "4\r\nWiki\r\n5\r\npedia\r\n0\r\n\r\n");
    assert(chunked_ok);
    assert(chunked == "Wikipedia");

    let token = goose_wa::base64_url_encode(file_enc_sha256, false);
    assert(token.len == 43);
    for byte in token {
        assert(byte != '+' && byte != '/' && byte != '=');
    }
}
