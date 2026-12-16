using Dino.Entities;
using Xmpp;
using Xmpp.Xep;
using Gee;
using Gtk;

public class Dino.Ui.ViewModel.ConversationDetails : Object {
    public signal void pin_changed();
    public signal void block_changed(BlockState action);
    public signal void notification_flipped();
    public signal void notification_changed(NotificationSetting setting);
    public signal void member_affiliation_changed(Jid real_jid, Muc.Affiliation new_affiliation);
    public signal void ban(Jid real_jid);
    public signal void private_message_started(Jid nick_jid);

    public enum BlockState {
        USER,
        DOMAIN,
        UNBLOCK
    }

    public enum NotificationOptions {
        ON_OFF,
        ON_HIGHLIGHT_OFF
    }

    public enum NotificationSetting {
        DEFAULT,
        ON,
        HIGHLIGHT,
        OFF
    }

    public ViewModel.AvatarPictureModel avatar { get; set; }
    public string name { get; set; }
    public bool pinned { get; set; }

    public NotificationSetting notification { get; set; }
    public NotificationOptions notification_options { get; set; }
    public bool notification_is_default { get; set; }

    public bool show_blocked { get; set; }
    public BlockState blocked { get; set; }

    public GLib.ListStore about_rows = new GLib.ListStore(typeof(PreferencesRow.Any));
    public string? account_jid { get; set; }

    public GLib.ListStore settings_rows = new GLib.ListStore(typeof(PreferencesRow.Any));
    public GLib.ListStore room_configuration_rows { get; set; }

    public bool show_members_tab { get; set; }
    public SortListModel members = new SortListModel(null, new MucMemberSorter());
    public bool members_only { get; set; }
}

public class MucMemberSorter : Sorter {

    public override Gtk.Ordering compare(GLib.Object? item1, GLib.Object? item2) {
        var member_list_row1 = (Dino.Ui.ViewModel.ConferenceMemberListRow) item1;
        var member_list_row2 = (Dino.Ui.ViewModel.ConferenceMemberListRow) item2;
        var test = new Xmpp.Xep.Muc.Affiliation[] { OWNER, ADMIN, MEMBER, NONE };
        var affiliation_ordering = new ArrayList<Xmpp.Xep.Muc.Affiliation>.wrap(test);

        var affiliation_sorting = affiliation_ordering.index_of(member_list_row1.affiliation) - affiliation_ordering.index_of(member_list_row2.affiliation);
        if (affiliation_sorting == 0) {
            return Ordering.from_cmpfunc(member_list_row1.name.collate(member_list_row2.name));
        }

        return Ordering.from_cmpfunc(affiliation_sorting);
    }

    public override Gtk.SorterOrder get_order() {
        return SorterOrder.TOTAL;
    }
}

public class Dino.Ui.Model.ConversationDetails : Object {
    public Conversation conversation { get; set; }
    public Dino.Model.ConversationDisplayName display_name { get; set; }
    public DataForms.DataForm? data_form { get; set; }
    public string? data_form_bak;
    public bool blocked { get; set; }
    public bool domain_blocked { get; set; }
    public int utc_offset_minutes { get; set; default = int.MIN; }

    public Gee.List<string> disco_features = new ArrayList<string>();
    public Muc.Affiliation own_affiliation { get; set; default = Muc.Affiliation.NONE; }

    public GLib.ListStore members { get; set; }
    public Room? room { get; set; }

    public void populate(StreamInteractor stream_interactor, Conversation conversation) {
        this.conversation = conversation;
        this.display_name = stream_interactor.get_module(ContactModels.IDENTITY).get_display_name_model(conversation);
        this.blocked = stream_interactor.get_module(BlockingManager.IDENTITY).is_blocked(this.conversation.account, this.conversation.counterpart);
        this.domain_blocked = stream_interactor.get_module(BlockingManager.IDENTITY).is_blocked(this.conversation.account, this.conversation.counterpart.domain_jid);

        if (conversation.type_ == Conversation.Type.GROUPCHAT) {
            stream_interactor.get_module(MucManager.IDENTITY).get_config_form.begin(conversation.account, conversation.counterpart, (_, res) => {
                this.data_form = stream_interactor.get_module(MucManager.IDENTITY).get_config_form.end(res);
                if (this.data_form == null) return;
                this.data_form_bak = this.data_form.stanza_node.to_string();
            });
        }
        if (conversation.type_ == Conversation.Type.CHAT) {
            stream_interactor.get_module(EntityInfo.IDENTITY).get_utc_offset_minutes_for_bare_jid.begin(conversation.account, conversation.counterpart, (_, res) => {
                this.utc_offset_minutes = stream_interactor.get_module(EntityInfo.IDENTITY).get_utc_offset_minutes_for_bare_jid.end(res);
            });
        }

        if (conversation.type_ == GROUPCHAT) {
            var muc_manager = stream_interactor.get_module(MucManager.IDENTITY);

            this.members = stream_interactor.get_module(MucModels.IDENTITY).get_conference_members(conversation.counterpart, conversation.account);
            this.room = stream_interactor.get_module(MucModels.IDENTITY).create_room_model(conversation);

            this.disco_features = stream_interactor.get_module(EntityInfo.IDENTITY).get_features_offline(conversation.account, conversation.counterpart);

            own_affiliation = muc_manager.get_own_affiliation(conversation) ?? Muc.Affiliation.NONE;
        }
    }
}

public class Dino.Ui.ViewModel.ConferenceMemberListRow : Object {
    public signal void member_affiliation_changed(Muc.Affiliation new_affiliation);
    public signal void ban();
    public signal void private_message_started();

    public ViewModel.AvatarPictureModel avatar { get; set; }
    public string name { get; set; }
    public string jid { get; set; }
    public bool show_jid { get; set; }
    public Xmpp.Xep.Muc.Affiliation affiliation { get; set; }
    public string? affiliation_str { get; set; }

    public bool show_grant_membership { get; set; }
    public bool show_revoke_membership { get; set; }
    public bool show_change_privileges { get; set; }
    public bool show_ban { get; set; }

    construct {
        this.bind_property("affiliation", this, "affiliation-str", BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL, (_, from_value, ref to_value) => {
            to_value = affiliation_to_str((Xmpp.Xep.Muc.Affiliation) from_value);
            return true;
        });
    }

    private string? affiliation_to_str(Xmpp.Xep.Muc.Affiliation affiliation) {
        switch (affiliation) {
            case OWNER: return _("Owner");
            case ADMIN: return _("Admin");
            case MEMBER: return _("Member");
            default: return null;
        }
    }
}