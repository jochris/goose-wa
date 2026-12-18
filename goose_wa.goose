import .errors;
import .logger;
import .config;
import .client.client;
import .client.connect;
import .client.events;
import .client.group;
import .client.media;
import .client.pairing;
import .client.presence;
import .client.receive;
import .client.send;
import .client.store;
import .pairing.code;
import .pairing.logout;
import .pairing.qr;
import .pairing.types;
import .pairing.wait;
import .protocol.codec.compression;
import .protocol.codec.jid;
import .protocol.codec.node;
import .protocol.codec.node_decode;
import .protocol.codec.node_encode;
import .protocol.codec.node_query;
import .protocol.codec.protobuf;
import .protocol.codec.string;
import .protocol.codec.string_decode;
import .protocol.codec.token;
import .protocol.codec.token_double;
import .protocol.codec.token_single;
import .protocol.crypto.crypto;
import .protocol.crypto.prekeys;
import .protocol.crypto.sender_key;
import .protocol.crypto.signal_message;
import .protocol.crypto.signal_session;
import .protocol.group.group_message;
import .protocol.group.retry_receipt;
import .protocol.identity.lid_pn;
import .protocol.identity.usync;
import .protocol.media.dm_media;
import .protocol.media.document_video;
import .protocol.media.document_video_send;
import .protocol.media.group_media;
import .protocol.media.http_client;
import .protocol.media.media;
import .protocol.media.media_generic;
import .protocol.media.sticker_audio;
import .protocol.media.sticker_audio_send;
import .protocol.media.sticker_metadata;
import .protocol.message.interactive;
import .protocol.message.message_receive;
import .protocol.message.message_send;
import .protocol.message.quote_reaction;
import .protocol.transport.connection;
import .protocol.transport.noise;
import .protocol.transport.request;
import .protocol.transport.transport;
import .store.backup;
import .store.device;
import .store.identity;
import .store.lid_cache;
import .store.prekey;
import .store.sender_key;
import .store.session;
import .store.signal_store;
import .types.chat;
import .types.event;
import .types.group;
import .types.jid;
import .types.media;
import .types.message;
import .types.presence;
import .types.receipt;

namespace goose_wa;

fn codec_encode_jid(jid: JID) -> u8[>..], bool {
    var dictionary = CodecTokenDictionary {};
    return codec_encode_jid_components(
        jid.user, jid.server, actual_agent(jid), jid.device, jid.integrator,
        dictionary, false);
}

fn codec_decode_jid(data: const u8[:], at: i64) -> JID, i64, bool {
    var dictionary = CodecTokenDictionary {};
    let user, server, agent, device, integrator, next, ok =
        codec_decode_jid_components(data, at, dictionary, false);
    if !ok { return JID { .. }, at, false; }
    var raw_agent = agent;
    if agent == AGENT_USER || agent == AGENT_LID ||
       agent == AGENT_HOSTED || agent == AGENT_HOSTED_LID {
        raw_agent = AGENT_USER;
    }
    return JID {
        user:       user,
        raw_agent:  raw_agent,
        device:     device,
        integrator: integrator,
        server:     server,
    }, next, true;
}

fn binary_node_add_jid_attribute(tree: BinaryNodeTree&, node_index: i64,
                                 key: u8[:], jid: JID) -> bool {
    return binary_node_add_jid_attribute_components(
        tree, node_index, key, jid.user, jid.server,
        actual_agent(jid), jid.device, jid.integrator);
}

fn binary_node_jid_attribute(tree: BinaryNodeTree&, node_index: i64,
                             attribute_index: i64) -> JID, bool {
    if node_index < 0 || node_index >= tree.nodes.len ||
       attribute_index < 0 ||
       attribute_index >= tree.nodes[node_index].attribute_count {
        return JID { .. }, false;
    }
    let node = tree.nodes[node_index];
    let attribute_ref_index = node.attribute_start + attribute_index;
    if attribute_ref_index < 0 || attribute_ref_index >= tree.attributes.len {
        return JID { .. }, false;
    }
    let attribute = tree.attributes[attribute_ref_index];
    if !attribute.is_jid { return JID { .. }, false; }
    let user_end = attribute.jid_user_start + attribute.jid_user_length;
    let server_end = attribute.jid_server_start + attribute.jid_server_length;
    if attribute.jid_user_start < 0 || attribute.jid_user_length < 0 ||
       attribute.jid_user_length > 64 ||
       user_end > tree.bytes.len || attribute.jid_server_start < 0 ||
       attribute.jid_server_length == 0 || attribute.jid_server_length > 64 ||
       server_end > tree.bytes.len {
        return JID { .. }, false;
    }
    var raw_agent = attribute.jid_agent;
    if raw_agent == AGENT_USER || raw_agent == AGENT_LID ||
       raw_agent == AGENT_HOSTED || raw_agent == AGENT_HOSTED_LID {
        raw_agent = AGENT_USER;
    }
    return JID {
        user:       tree.bytes[attribute.jid_user_start..user_end],
        raw_agent:  raw_agent,
        device:     attribute.jid_device,
        integrator: attribute.jid_integrator,
        server:     tree.bytes[attribute.jid_server_start..server_end],
    }, true;
}
