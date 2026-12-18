namespace goose_wa;

let CODEC_DICT_VERSION: u8 = 3;
let CODEC_DICTIONARY_0: u8 = 236;
let CODEC_DICTIONARY_1: u8 = 237;
let CODEC_DICTIONARY_2: u8 = 238;
let CODEC_DICTIONARY_3: u8 = 239;
let CODEC_INTEROP_JID:  u8 = 245;
let CODEC_FB_JID:       u8 = 246;
let CODEC_AD_JID:       u8 = 247;
let CODEC_LIST_8:       u8 = 248;
let CODEC_LIST_16:      u8 = 249;
let CODEC_JID_PAIR:     u8 = 250;
let CODEC_HEX_8:        u8 = 251;
let CODEC_BINARY_8:     u8 = 252;
let CODEC_BINARY_20:    u8 = 253;
let CODEC_BINARY_32:    u8 = 254;
let CODEC_NIBBLE_8:     u8 = 255;

struct CodecDictionaryEntry {
    page:   u8,
    index:  u8,
    start:  i64,
    length: i64,
}

root struct CodecTokenDictionary {
    entries: CodecDictionaryEntry[>..] = [],
    bytes:   u8[>..]                   = [],
}

fn codec_dictionary_add(dictionary: CodecTokenDictionary&, page: u8,
                        index: u8, value: u8[:]) -> bool {
    if page > 3 || value.len == 0 { return false; }
    for i in dictionary.entries.len {
        if dictionary.entries[i].page == page &&
           dictionary.entries[i].index == index {
            let start = dictionary.bytes.len;
            dictionary.bytes.append(value);
            dictionary.entries[i].start = start;
            dictionary.entries[i].length = value.len;
            return true;
        }
    }
    let start = dictionary.bytes.len;
    dictionary.bytes.append(value);
    dictionary.entries.push(CodecDictionaryEntry {
        page:   page,
        index:  index,
        start:  start,
        length: value.len,
    });
    return true;
}

fn codec_dictionary_lookup(dictionary: CodecTokenDictionary&, page: u8,
                           index: u8) -> u8[>..], bool {
    for entry in dictionary.entries {
        if entry.page == page && entry.index == index {
            if entry.start < 0 || entry.length <= 0 ||
               entry.start + entry.length > dictionary.bytes.len {
                return [], false;
            }
            var value: u8[>..] = [];
            value.append(dictionary.bytes[entry.start..entry.start + entry.length]);
            return value, true;
        }
    }
    return [], false;
}

fn codec_dictionary_index(dictionary: CodecTokenDictionary&,
                          value: u8[:]) -> u8, u8, bool {
    for entry in dictionary.entries {
        if entry.start >= 0 && entry.length == value.len &&
           entry.start + entry.length <= dictionary.bytes.len &&
           dictionary.bytes[entry.start..entry.start + entry.length] == value {
            return entry.page, entry.index, true;
        }
    }
    return 0, 0, false;
}
