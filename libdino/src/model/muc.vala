using Xmpp;
using Xmpp.Xep;
using Gee;

using Dino.Entities;

namespace Dino {
    public class ConferenceMember : Object {
        public Jid? nick_jid { owned get { return nick_jids.size > 0 ? nick_jids[0] : null; } }
        public ArrayList<Jid> nick_jids = new ArrayList<Jid>();
        public Jid? real_jid { get; set; }
        public Xmpp.Xep.Muc.Affiliation affiliation { get; set; }
    }

    private class MucDetails : Object {
        public GLib.ListStore member_list_store = new GLib.ListStore(typeof(Dino.ConferenceMember));
        public HashMap<Jid, ConferenceMember> member_by_real_jid = new HashMap<Jid, ConferenceMember>();
        public HashMap<Jid, ConferenceMember> member_by_nick_jid = new HashMap<Jid, ConferenceMember>();

        public void set_members(Gee.List<ConferenceMember> members) {
            foreach (ConferenceMember member in members) {
                add_member(member);
            }
        }

        public void add_member(ConferenceMember member) {
            this.member_list_store.append(member);
            if (member.real_jid != null) this.member_by_real_jid[member.real_jid] = member;
            foreach (var nick_jid in member.nick_jids) {
                this.member_by_nick_jid[nick_jid] = member;
            }
        }

        public void remove_member(ConferenceMember member) {
            int position = get_position(member);
            if (position != -1) {
                member_list_store.remove(position);
                if (member.real_jid != null) this.member_by_real_jid.unset(member.real_jid);
                foreach (var nick_jid in member.nick_jids) {
                    this.member_by_nick_jid.unset(nick_jid);
                }
            }
        }

        public int get_position(ConferenceMember member) {
            uint position;
            bool exists = member_list_store.find(member, out position);
            if (exists) {
                return (int) position;
            } else {
                return -1;
            }
        }

        public void announce_changed(ConferenceMember member) {
            var position = get_position(member);
            if (position != -1) {
                member_list_store.items_changed(position, 1, 1);
            }
        }
    }

    public class MucModels : StreamInteractionModule, Object {
        public static ModuleIdentity<MucModels> IDENTITY = new ModuleIdentity<MucModels>("muc_models");
        public string id { get { return IDENTITY.id; } }

        private StreamInteractor stream_interactor;
        private MucManager muc_manager;
        private Database db;

        private HashMap<Conversation, MucDetails> muc_details = new HashMap<Conversation, MucDetails>(Conversation.hash_func, Conversation.equals_func);

        public static void start(StreamInteractor stream_interactor, Database db) {
            MucModels m = new MucModels(stream_interactor, db);
            stream_interactor.add_module(m);
        }

        private MucModels(StreamInteractor stream_interactor, Database db) {
            this.stream_interactor = stream_interactor;
            this.db = db;
            this.muc_manager = stream_interactor.get_module(MucManager.IDENTITY);

            stream_interactor.get_module(MucManager.IDENTITY).room_occupants_updated.connect((account, muc_jid, affiliation_changes) => {
                MucDetails? muc_details = get_muc_details(muc_jid, account);
                if (muc_details == null) return;

                // The person isn't online, otherwise we'd have gotten a presence with the update instead
                foreach (Jid real_jid in affiliation_changes.keys) {
                    var affiliation = affiliation_changes[real_jid];

                    ConferenceMember? conference_member = muc_details.member_by_real_jid[real_jid];
                    if (affiliation == Muc.Affiliation.NONE || affiliation == Muc.Affiliation.OUTCAST) {
                        if (conference_member != null) {
                            muc_details.remove_member(conference_member);
                        }
                    } else if (conference_member != null) {
                        if (conference_member.affiliation != affiliation) {
                            conference_member.affiliation = affiliation;
                            muc_details.announce_changed(conference_member);
                        }
                    } else {
                        muc_details.add_member(new ConferenceMember() {
                            real_jid = real_jid,
                            affiliation = affiliation
                        });
                    }
                }
            });

            stream_interactor.get_module(PresenceManager.IDENTITY).show_received.connect((nick_jid, account) => {
                Jid muc_jid = nick_jid.bare_jid;
                MucDetails? muc_details = get_muc_details(muc_jid, account);
                if (muc_details == null) return;

                Jid? real_jid = muc_manager.get_real_jid(nick_jid, account);
                Muc.Affiliation affiliation = muc_manager.get_affiliation(muc_jid, nick_jid, account) ?? Muc.Affiliation.NONE;

                if (muc_details.member_by_nick_jid.has_key(nick_jid)) {
                    var conference_member = muc_details.member_by_nick_jid[nick_jid];
                    if (conference_member.affiliation != affiliation) {
                        conference_member.affiliation = affiliation;
                        muc_details.announce_changed(conference_member);
                    }
                } else if (real_jid != null && muc_details.member_by_real_jid.has_key(real_jid)) {
                    var conference_member = muc_details.member_by_real_jid[real_jid];
                    conference_member.nick_jids.add(nick_jid);
                    conference_member.affiliation = affiliation;
                    muc_details.member_by_nick_jid[nick_jid] = conference_member;
                    muc_details.announce_changed(conference_member);
                } else {
                    var conference_member = new ConferenceMember() {
                        real_jid = real_jid,
                        affiliation = affiliation
                    };
                    conference_member.nick_jids.add(nick_jid);
                    muc_details.add_member(conference_member);
                }
            });

            stream_interactor.get_module(PresenceManager.IDENTITY).received_offline_presence.connect((nick_jid, account) => {
                Jid muc_jid = nick_jid.bare_jid;
                MucDetails? muc_details = get_muc_details(muc_jid, account);
                if (muc_details == null) return;

                ConferenceMember? conference_member = muc_details.member_by_nick_jid[nick_jid];
                if (conference_member != null) {
                    muc_details.member_by_nick_jid.unset(nick_jid);

                    // If we know the real_jid of a member/admin/owner, keep the entry
                    var keep_occupant = conference_member.real_jid != null && conference_member.affiliation.greater_or_equal(Muc.Affiliation.MEMBER);

                    if (keep_occupant || conference_member.nick_jids.size > 1) {
                        conference_member.nick_jids.remove(nick_jid);
                        muc_details.announce_changed(conference_member);
                    } else {
                        muc_details.remove_member(conference_member);
                    }
                }
            });
        }

        private MucDetails? get_muc_details(Jid muc_jid, Account account) {
            Conversation? conversation = stream_interactor.get_module(ConversationManager.IDENTITY).get_conversation(muc_jid, account, Conversation.Type.GROUPCHAT);
            if (conversation == null) return null;
            return muc_details[conversation];
        }

        private MucDetails? create_new_muc_details(Jid muc_jid, Account account) {
            Conversation? conversation = stream_interactor.get_module(ConversationManager.IDENTITY).get_conversation(muc_jid, account, Conversation.Type.GROUPCHAT);
            if (conversation == null) return null;

            MucDetails muc_detail = new MucDetails();
            muc_details[conversation] = muc_detail;

            return muc_detail;
        }

        public GLib.ListStore get_conference_members(Jid muc_jid, Account account) {
            HashMap<Jid, ConferenceMember> members_by_real_jid = new HashMap<Jid, ConferenceMember>(Jid.hash_bare_func, Jid.equals_bare_func);
            Gee.List<ConferenceMember> members = new ArrayList<ConferenceMember>();

            var qry = db.muc_affiliation.select()
                    .with(db.muc_affiliation.account_id, "=", account.id)
                    .with(db.muc_affiliation.muc_jid_id, "=", db.get_jid_id(muc_jid));

            foreach (Qlite.Row affiliation_row in qry) {
                var conference_member = new ConferenceMember() {
                    real_jid = db.get_jid_by_id(affiliation_row[db.muc_affiliation.real_jid_id]),
                    affiliation = (Xep.Muc.Affiliation) affiliation_row[db.muc_affiliation.affiliation]
                };
                members.add(conference_member);
                members_by_real_jid[conference_member.real_jid] = conference_member;
            }

            Gee.List<Jid>? occupants = muc_manager.get_occupants(muc_jid, account);
            foreach (Jid nick_jid in occupants) {
                Jid? real_jid = muc_manager.get_real_jid(nick_jid, account);
                if (real_jid != null && members_by_real_jid.has_key(real_jid)) {
                    members_by_real_jid[real_jid].nick_jids.add(nick_jid);
                } else {
                    var affiliation = stream_interactor.get_module(MucManager.IDENTITY).get_affiliation(muc_jid, nick_jid, account) ?? Muc.Affiliation.NONE;
                    var conference_member = new ConferenceMember() {
                        real_jid = real_jid,
                        affiliation = affiliation
                    };
                    conference_member.nick_jids.add(nick_jid);

                    if (real_jid != null) members_by_real_jid[real_jid] = conference_member;
                    members.add(conference_member);
                }
            }

            var muc_details = create_new_muc_details(muc_jid, account);
            muc_details.set_members(members);

            return muc_details.member_list_store;
        }
    }
}