namespace goose_wa;

enum GroupRole {
    Member,
    Admin,
    SuperAdmin,
}

struct GroupParticipant {
    jid:       JID,
    alternate: JID,
    role:      GroupRole = GroupRole.Member,
}

struct GroupSummary {
    jid:               JID,
    subject:           u8[..128] = "",
    addressing_mode:   u8[..16]  = "",
    participant_count: i64       = 0,
}

fn group_role_name(role: GroupRole) -> u8[:] {
    return match role {
        Admin => "admin",
        SuperAdmin => "superadmin",
        _ => "member",
    };
}

fn group_role_from_name(name: u8[:]) -> GroupRole {
    if name == "admin" { return GroupRole.Admin; }
    if name == "superadmin" { return GroupRole.SuperAdmin; }
    return GroupRole.Member;
}

fn group_participant_is_admin(participant: GroupParticipant) -> bool {
    return participant.role != GroupRole.Member;
}

fn group_summary(group: JoinedGroup) -> GroupSummary {
    return GroupSummary {
        jid:               group.jid, subject: group.subject,
        addressing_mode:   group.addressing_mode,
        participant_count: group.participant_count,
    };
}

fn group_info_summary(info: GroupInfo&) -> GroupSummary {
    return GroupSummary {
        jid:               info.jid, subject: info.subject,
        addressing_mode:   info.addressing_mode,
        participant_count: info.participants.len,
    };
}

fn group_participant(info: GroupInfo&, index: i64)
    -> GroupParticipant, bool {
    if index < 0 || index >= info.participants.len {
        return GroupParticipant {
            jid: JID { .. }, alternate: JID { .. },
        }, false;
    }
    var alternate = JID { .. };
    if index < info.alternates.len { alternate = info.alternates[index]; }
    var role = GroupRole.Member;
    if index < info.participant_roles.len {
        role = match info.participant_roles[index] {
            1 => GroupRole.Admin,
            2 => GroupRole.SuperAdmin,
            _ => GroupRole.Member,
        };
    }
    return GroupParticipant {
        jid: info.participants[index], alternate: alternate, role: role,
    }, true;
}
