import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn append_be_u32(out: u8[>..]&, value: i64) {
    out.push(((value >> 24) & 255) as! u8);
    out.push(((value >> 16) & 255) as! u8);
    out.push(((value >> 8) & 255) as! u8);
    out.push((value & 255) as! u8);
}

fn append_box(out: u8[>..]&, tag: u8[:], body: u8[:]) {
    append_be_u32(out, body.len + 8);
    out.append(tag);
    out.append(body);
}

fn main() {
    var media_key: u8[>..] = [];
    for i in 32 { media_key.push((i + 41) as! u8); }

    var pdf: u8[>..] = [];
    pdf.append("%PDF-1.7\n");
    for i in 256 { pdf.push((i * 7) as! u8); }
    assert(goose_wa::document_mimetype(pdf, "laporan.PDF") ==
           "application/pdf");
    assert(goose_wa::document_mimetype(pdf, "data.bin") ==
           "application/pdf");
    var zip: u8[>..] = [80, 75, 3, 4];
    for i in 64 { zip.push(i as! u8); }
    assert(goose_wa::document_mimetype(zip, "surat.docx") ==
           "application/vnd.openxmlformats-officedocument.wordprocessingml.document");
    assert(goose_wa::document_mimetype(zip, "arsip.zip") ==
           "application/zip");

    let doc_encrypted, doc_sha256, doc_enc_sha256, doc_enc_ok =
        goose_wa::encrypt_media_for(
            pdf, media_key, "WhatsApp Document Keys");
    assert(doc_enc_ok);
    let doc_decrypted, doc_dec_ok = goose_wa::decrypt_media_for(
        doc_encrypted, media_key, doc_sha256, doc_enc_sha256,
        "WhatsApp Document Keys");
    assert(doc_dec_ok);
    assert(doc_decrypted == pdf);
    let _, doc_wrong_ok = goose_wa::decrypt_media_for(
        doc_encrypted, media_key, doc_sha256, doc_enc_sha256,
        "WhatsApp Video Keys");
    assert(!doc_wrong_ok);

    var doc_uploaded = goose_wa::UploadedMedia {
        url:             "", direct_path: "", media_key: "", file_sha256: "",
        file_enc_sha256: "", file_length: pdf.len,
        mimetype:        "application/pdf", width: 0, height: 0,
        seconds:         0, ptt: false, is_animated: false,
    };
    doc_uploaded.url = "https://mmg.whatsapp.net/document";
    doc_uploaded.direct_path = "/v/t62.7118-24/document?ccb=11-4";
    doc_uploaded.media_key = media_key;
    doc_uploaded.file_sha256 = doc_sha256;
    doc_uploaded.file_enc_sha256 = doc_enc_sha256;
    doc_uploaded.file_name = "laporan.pdf";
    doc_uploaded.title = "laporan.pdf";
    doc_uploaded.caption = "test";
    doc_uploaded.page_count = 3;
    let doc_message = goose_wa::wa_document_message_bytes(doc_uploaded);
    var document = goose_wa::DocumentInfo {};
    assert(goose_wa::parse_document_info(doc_message, document));
    assert(document.url == doc_uploaded.url);
    assert(document.direct_path == doc_uploaded.direct_path);
    assert(document.mimetype == "application/pdf");
    assert(document.file_name == "laporan.pdf");
    assert(document.title == "laporan.pdf");
    assert(document.caption == "test");
    assert(document.media_key == media_key);
    assert(document.file_sha256 == doc_sha256);
    assert(document.file_enc_sha256 == doc_enc_sha256);
    assert(document.file_length == pdf.len);
    assert(document.page_count == 3);

    var mvhd: u8[>..] = [];
    for i in 12 { mvhd.push(0); }
    append_be_u32(mvhd, 1000);
    append_be_u32(mvhd, 2500);
    for i in 80 { mvhd.push(0); }
    var tkhd: u8[>..] = [];
    for i in 76 { tkhd.push(0); }
    append_be_u32(tkhd, 640 << 16);
    append_be_u32(tkhd, 360 << 16);
    var trak: u8[>..] = [];
    append_box(trak, "tkhd", tkhd);
    var moov: u8[>..] = [];
    append_box(moov, "mvhd", mvhd);
    append_box(moov, "trak", trak);
    var mp4:  u8[>..] = [];
    var ftyp: u8[>..] = [];
    ftyp.append("isom");
    append_be_u32(ftyp, 512);
    ftyp.append("isomiso2");
    append_box(mp4, "ftyp", ftyp);
    append_box(mp4, "moov", moov);
    for i in 128 { mp4.push((i * 3) as! u8); }
    let video_mime, video_mime_ok =
        goose_wa::video_mimetype(mp4, "klip.mp4");
    assert(video_mime_ok);
    assert(video_mime == "video/mp4");
    let seconds, width, height = goose_wa::mp4_video_metadata(mp4);
    assert(seconds == 3);
    assert(width == 640);
    assert(height == 360);

    let vid_encrypted, vid_sha256, vid_enc_sha256, vid_enc_ok =
        goose_wa::encrypt_media_for(
            mp4, media_key, "WhatsApp Video Keys");
    assert(vid_enc_ok);
    let vid_decrypted, vid_dec_ok = goose_wa::decrypt_media_for(
        vid_encrypted, media_key, vid_sha256, vid_enc_sha256,
        "WhatsApp Video Keys");
    assert(vid_dec_ok);
    assert(vid_decrypted == mp4);

    var vid_uploaded = goose_wa::UploadedMedia {
        url:             "", direct_path: "", media_key: "", file_sha256: "",
        file_enc_sha256: "", file_length: mp4.len,
        mimetype:        "video/mp4", width: width, height: height,
        seconds:         seconds, ptt: false, is_animated: false,
    };
    vid_uploaded.url = "https://mmg.whatsapp.net/video";
    vid_uploaded.direct_path = "/v/t62.7118-24/video?ccb=11-4";
    vid_uploaded.media_key = media_key;
    vid_uploaded.file_sha256 = vid_sha256;
    vid_uploaded.file_enc_sha256 = vid_enc_sha256;
    vid_uploaded.caption = "test";
    vid_uploaded.gif_playback = true;
    let vid_message = goose_wa::wa_video_message_bytes(vid_uploaded);
    var video = goose_wa::VideoInfo {};
    assert(goose_wa::parse_video_info(vid_message, video));
    assert(video.url == vid_uploaded.url);
    assert(video.direct_path == vid_uploaded.direct_path);
    assert(video.mimetype == "video/mp4");
    assert(video.caption == "test");
    assert(video.media_key == media_key);
    assert(video.file_sha256 == vid_sha256);
    assert(video.file_enc_sha256 == vid_enc_sha256);
    assert(video.file_length == mp4.len);
    assert(video.seconds == 3);
    assert(video.width == 640);
    assert(video.height == 360);
    assert(video.gif_playback);

    var dsm_inner: u8[>..] = [];
    signal::proto_field_bytes(dsm_inner, 1, "628123456789@s.whatsapp.net");
    signal::proto_field_bytes(dsm_inner, 2, vid_message);
    var wrapped: u8[>..] = [];
    signal::proto_field_bytes(wrapped, 31, dsm_inner);
    var wrapped_video = goose_wa::VideoInfo {};
    assert(goose_wa::parse_video_info(wrapped, wrapped_video));
    assert(wrapped_video.direct_path == vid_uploaded.direct_path);
}
