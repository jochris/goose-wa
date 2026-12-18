import .client.client;
import .client.events;
import .pairing.code;
import .pairing.types;
import .protocol.codec.jid;
import .protocol.codec.node;
import .protocol.codec.node_decode;
import .protocol.codec.node_encode;
import .protocol.codec.string;
import .protocol.codec.string_decode;
import .protocol.codec.token;
import .protocol.codec.token_double;
import .protocol.codec.token_single;
import .protocol.compression;
import .protocol.connection;
import .protocol.crypto;
import .protocol.dm_media;
import .protocol.group_media;
import .protocol.group_message;
import .protocol.http_client;
import .protocol.interactive;
import .protocol.lid_pn;
import .protocol.media;
import .protocol.media_generic;
import .protocol.message_receive;
import .protocol.message_send;
import .protocol.node_query;
import .protocol.noise;
import .protocol.prekeys;
import .protocol.protobuf;
import .protocol.quote_reaction;
import .protocol.request;
import .protocol.retry_receipt;
import .protocol.sender_key;
import .protocol.signal_message;
import .protocol.signal_session;
import .protocol.sticker_audio;
import .protocol.sticker_metadata;
import .protocol.sticker_audio_send;
import .protocol.transport;
import .protocol.usync;
import .store.device;
import .store.identity;
import .store.signal_store;
import .types.jid;
import .types.message;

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
