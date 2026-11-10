using Dino.Entities;
using Xmpp;
using Xmpp.Xep;
using Gee;
using Gtk;

namespace Dino.Ui {
    [GtkTemplate (ui = "/im/dino/Dino/create_room_dialog.ui")]
    public class CreateRoomDialog : Adw.Dialog {
        [GtkChild] public unowned Adw.HeaderBar headerbar;
        [GtkChild] public unowned Box box;
        [GtkChild] public unowned Adw.PreferencesGroup account_preferences_group;
        [GtkChild] public unowned Adw.ComboRow account_row;
        [GtkChild] public unowned Adw.ToggleGroup public_private_toggle_group;
        [GtkChild] public unowned Label public_private_description_label;
        [GtkChild] public unowned Adw.EntryRow name_row;
        [GtkChild] public unowned Adw.EntryRow jid_row;
        [GtkChild] public unowned Adw.EntryRow nick_row;
        [GtkChild] public unowned Gtk.Label jid_error_label;
        [GtkChild] public unowned Button create_button;

        private HashMap<Account, Jid> muc_server_by_account = new HashMap<Account, Jid>(Account.hash_func, Account.equals_func);
        private HashMap<int, Account> account_by_combo_idx = new HashMap<int, Account>();

        private Account selected_account;
        private bool edited_jid = false;
        private string random_localpart = "%08x".printf(Random.next_int());

        public CreateRoomDialog(StreamInteractor stream_interactor) {
            this.title = _("Create new Group or Channel");

            var accounts = stream_interactor.get_accounts();
            if (accounts.is_empty) return;

            StringList list_store = new StringList(null);
            int i = 0;
            foreach (var account in accounts) {
                list_store.append(account.bare_jid.to_string());
                account_by_combo_idx[i++] = account;
            }
            account_row.model = list_store;
            account_row.notify["selected"].connect(() => {
                selected_account = accounts[(int)account_row.selected];
                update_values();
                nick_row.text = selected_account.alias ?? selected_account.localpart;
            });

            account_row.visible = accounts.size > 1;

            selected_account = accounts[0];
            nick_row.text = selected_account.alias ?? selected_account.localpart;

            muc_server_by_account = stream_interactor.get_module(MucManager.IDENTITY).default_muc_server;

            public_private_toggle_group.notify["active-name"].connect((obj, spec) => {
                update_public_private();
                probe_muc_update_continue_button(stream_interactor);
            });

            name_row.apply.connect(() => {
                update_values();
                if (name_row.text != "") {
                    probe_muc_update_continue_button(stream_interactor);
                }
            });

            jid_row.apply.connect(() => {
                edited_jid = true;
                probe_muc_update_continue_button(stream_interactor);
            });

            create_button.clicked.connect(() => {
                Jid muc_jid;
                try {
                    muc_jid = Jid.from_string(jid_row.text);
                } catch (Error e) {
                    return;
                }

                string? muc_name = name_row.text != "" ? name_row.text : null;
                bool muc_private = public_private_toggle_group.active_name == "private";
                stream_interactor.get_module(MucManager.IDENTITY).create_muc.begin(selected_account, muc_jid, nick_row.text, muc_private, muc_name, (_o, res) => {
                    Xep.Muc.JoinResult? join_result = stream_interactor.get_module(MucManager.IDENTITY).create_muc.end(res);
                    if (join_result == null) {
                        jid_error_label.label = "Error";
                        return;
                    }

                    if (join_result.nick != null && join_result.newly_created) {
                        Conversation joined_conversation = stream_interactor.get_module(ConversationManager.IDENTITY).create_conversation(muc_jid, selected_account, Conversation.Type.GROUPCHAT);
                        joined_conversation.nickname = nick_row.text;
                        stream_interactor.get_module(ConversationManager.IDENTITY).start_conversation(joined_conversation);
                        close();
                    } else if (join_result.muc_error != null) {
                        if (join_result.muc_error == Xep.Muc.MucEnterError.CREATION_RESTRICTED) {
                            jid_error_label.label = _("Room creation is restricted on this server");
                        } else {
                            jid_error_label.label = join_result.muc_error.to_string();
                        }
                    } else {
                        jid_error_label.label = "Error";
                    }
                });
            });

            update_public_private();
            update_values();
            probe_muc_update_continue_button(stream_interactor);
        }

        private void probe_muc_update_continue_button(StreamInteractor stream_interactor) {
            Jid muc_jid;
            try {
                muc_jid = Jid.from_string(jid_row.text);
            } catch (Error e) {
                create_button.sensitive = false;
                return;
            }
            if (muc_jid.localpart == null) {
                create_button.sensitive = false;
                return;
            }

            stream_interactor.get_module(MucManager.IDENTITY).probe_muc.begin(selected_account, muc_jid, (_, res) => {
                MucManager.ProbeMucResult? probe_result = stream_interactor.get_module(MucManager.IDENTITY).probe_muc.end(res);
                update_jid_error_label(probe_result);

                create_button.sensitive = probe_result != null && probe_result == MucManager.ProbeMucResult.MUC_NOT_EXISTS;
            });
        }

        private void update_public_private() {
            string active_name = public_private_toggle_group.active_name;
            if (active_name == "private") {
                public_private_description_label.label = explanation_for_openness_setting(active_name);
                name_row.title = _("Name (optional)");
                create_button.label = _("Create Group");
            } else if (active_name == "public") {
                public_private_description_label.label = explanation_for_openness_setting(active_name);
                name_row.title = _("Name");
                create_button.label = _("Create Channel");
            }

            update_values();
        }

        private void update_jid_error_label(MucManager.ProbeMucResult? probe_result) {
            if (probe_result == MucManager.ProbeMucResult.MUC_EXISTS) {
                jid_error_label.label = _("Address is already in use");
            } else if (probe_result == MucManager.ProbeMucResult.SERVER_NOT_FOUND) {
                jid_error_label.label = _("Server not found");
            } else if (probe_result == MucManager.ProbeMucResult.OFFLINE) {
                jid_error_label.label = _("You are offline");
            } else {
                jid_error_label.label = "";
            }
        }

        private void update_values() {
            jid_row.sensitive = public_private_toggle_group.active_name == "private" ||
                    name_row.text != "" ||
                    !muc_server_by_account.contains(selected_account);
            if (!edited_jid) {
                jid_row.text = generate_jid_text();
                update_jid_error_label(null);
            }
        }

        private string generate_jid_text() {
            Jid? server_jid = muc_server_by_account[selected_account];
            if (server_jid == null) return "";

            switch (public_private_toggle_group.active_name) {
                case "public":
                    if (name_row.text != "") {
                        string localpart = name_row.text.strip().down().replace(" ", "-");
                        return localpart + "@" + server_jid.to_string();
                    } else {
                        return _("Auto-generated");
                    }
                    break;
                case "private":
                    return random_localpart + "@" + server_jid.to_string();
                    break;
                default:
                    return "";
            }
        }

        private string? get_server_for_account_idx(int account_idx) {
            Account? account = account_by_combo_idx[account_idx];

            if (account != null && muc_server_by_account.has_key(account)) {
                return muc_server_by_account[account].to_string();
            }
            return null;
        }

        private static string explanation_for_openness_setting(string openness) {
            string explanation = "";
            if (openness == "private") {
                explanation = _("Only invited people can find and join this room.");
            } else if (openness == "public") {
                explanation = _("Anyone can join this channel.");
            }
            return explanation + " " + _("You can change this from the conversation settings later.");
        }
    }


}