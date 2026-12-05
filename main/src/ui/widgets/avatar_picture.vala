using Dino.Entities;
using Gtk;
using Xmpp;

public class Dino.Ui.AvatarPictureModelService : StreamInteractionModule, Object {
    public static ModuleIdentity<AvatarPictureModelService> IDENTITY = new ModuleIdentity<AvatarPictureModelService>("avatar_picture_model_service");
    public string id { get { return IDENTITY.id; } }

    private class Contact {
        public weak ViewModel.AvatarPictureModel model;
        public WeakNotify on_model_finalized;
        public Account account;
        public Jid jid;

        public ViewModel.AvatarPictureTileModel tile = new ViewModel.AvatarPictureTileModel();

        public Contact(owned WeakNotify on_model_finalized) {
            this.on_model_finalized = (owned) on_model_finalized;
        }
    }

    private class Participant {
        public weak ViewModel.AvatarPictureModel model;
        public WeakNotify on_model_finalized;
        public Conversation conversation;
        public Jid jid;

        public Jid? primary_avatar_jid;
        public Jid? secondary_avatar_jid;

        public ViewModel.AvatarPictureTileModel tile = new ViewModel.AvatarPictureTileModel();

        public Participant(owned WeakNotify on_model_finalized) {
            this.on_model_finalized = (owned) on_model_finalized;
        }
    }

    private class Groupchat {
        public static ViewModel.AvatarPictureTileModel MORE_TILE = new ViewModel.AvatarPictureTileModel() { display_text = "+", background_color = Gdk.RGBA() { red = 0.5f, green = 0.5f, blue = 0.5f, alpha = 1.0f } };

        public weak ViewModel.AvatarPictureModel model;
        public WeakNotify on_model_finalized;
        public Conversation conversation;

        public ViewModel.AvatarPictureTileModel room_tile = new ViewModel.AvatarPictureTileModel() { display_text = "#" };
        public Gee.List<ViewModel.AvatarPictureModel> participants = new Gee.ArrayList<ViewModel.AvatarPictureModel>();

        public Groupchat(owned WeakNotify on_model_finalized) {
            this.on_model_finalized = (owned) on_model_finalized;
        }
    }

    private StreamInteractor stream_interactor;
    private AvatarManager avatar_manager { owned get { return stream_interactor.get_module(AvatarManager.IDENTITY); } }
    private MucManager muc_manager { owned get { return stream_interactor.get_module(MucManager.IDENTITY); } }
    private Gee.HashMap<Account, Gee.HashMap<Jid, Contact>> contacts = new Gee.HashMap<Account, Gee.HashMap<Jid, Contact>>(Account.hash_func, Account.equals_func);
    private Gee.HashMap<Account, Gee.HashMap<Jid, Participant>> participants =new Gee.HashMap<Account, Gee.HashMap<Jid, Participant>>(Account.hash_func, Account.equals_func);
    private Gee.HashMap<Account, Gee.HashMap<Jid, Groupchat>> groupchats = new Gee.HashMap<Account, Gee.HashMap<Jid, Groupchat>>(Account.hash_func, Account.equals_func);
    private Gee.HashMap<Account, Gee.HashMap<Jid, Gee.HashSet<Jid>>> participants_by_avatar_jid = new Gee.HashMap<Account, Gee.HashMap<Jid, Gee.HashSet<Jid>>>(Account.hash_func, Account.equals_func);
    private Gee.HashMap<Account, Gee.HashMap<Jid, Gee.HashSet<Jid>>> participants_by_room = new Gee.HashMap<Account, Gee.HashMap<Jid, Gee.HashSet<Jid>>>(Account.hash_func, Account.equals_func);

    public static void start(StreamInteractor stream_interactor) {
        AvatarPictureModelService m = new AvatarPictureModelService(stream_interactor);
        stream_interactor.add_module(m);
    }

    private AvatarPictureModelService(StreamInteractor stream_interactor) {
        this.stream_interactor = stream_interactor;
        avatar_manager.received_avatar.connect(on_received_avatar);
        avatar_manager.fetched_avatar.connect(on_received_avatar);
        stream_interactor.get_module(RosterManager.IDENTITY).updated_roster_item.connect(on_roster_updated);
        muc_manager.private_room_occupants_updated.connect(on_room_updated);
        muc_manager.room_info_updated.connect(on_room_updated);
    }

    public ViewModel.AvatarPictureModel get_model_for_conversation(Conversation conversation) {
        if (conversation.type_ != Conversation.Type.GROUPCHAT) {
            return get_model_for_participant(conversation, conversation.counterpart);
        }
        Account account = conversation.account;
        Jid room = conversation.counterpart;
        Groupchat? groupchat = map_get<Groupchat>(groupchats, account, room);
        if (groupchat != null) return groupchat.model;

        var model = new ViewModel.AvatarPictureModel() { tiles = new GLib.ListStore(typeof(ViewModel.AvatarPictureTileModel)) };
        groupchat = new Groupchat((obj) => {
            Groupchat? g = map_get<Groupchat>(groupchats, account, room);
            if (g != null && (Object) g.model == obj) map_unset<Groupchat>(groupchats, account, room);
        });
        groupchat.model = model;
        groupchat.conversation = conversation;
        float[] rgbf = Xep.ConsistentColor.string_to_rgbf(room.to_string());
        groupchat.room_tile.background_color = Gdk.RGBA() { red = rgbf[0], green = rgbf[1], blue = rgbf[2], alpha = 1.0f};
        map_set<Groupchat>(groupchats, account, room, groupchat);
        model.weak_ref(groupchat.on_model_finalized);

        update_groupchat(groupchat);
        return model;
    }

    public ViewModel.AvatarPictureModel get_model_for_jid(Account account, Jid jid) {
        Jid bare_jid = jid.bare_jid;
        Contact? contact = map_get<Contact>(contacts, account, bare_jid);
        if (contact != null) return contact.model;

        var model = new ViewModel.AvatarPictureModel() { tiles = new GLib.ListStore(typeof(ViewModel.AvatarPictureTileModel)) };
        contact = new Contact((obj) => {
            Contact? c = map_get<Contact>(contacts, account, bare_jid);
            if (c != null && (Object) c.model == obj) map_unset<Contact>(contacts, account, bare_jid);
        });
        contact.model = model;
        contact.account = account;
        contact.jid = bare_jid;
        float[] rgbf = Xep.ConsistentColor.string_to_rgbf(bare_jid.to_string());
        contact.tile.background_color = Gdk.RGBA() { red = rgbf[0], green = rgbf[1], blue = rgbf[2], alpha = 1.0f};
        ((GLib.ListStore) model.tiles).append(contact.tile);
        map_set<Contact>(contacts, account, bare_jid, contact);
        model.weak_ref(contact.on_model_finalized);

        update_contact_display_text(contact);
        update_tile_avatar(contact.tile, account, bare_jid, null);
        return model;
    }

    public ViewModel.AvatarPictureModel get_model_for_participant(Conversation conversation, Jid jid) {
        Account account = conversation.account;
        if (conversation.type_ == Conversation.Type.CHAT || !jid.equals_bare(conversation.counterpart)) {
            return get_model_for_jid(account, jid);
        }

        Participant? participant = map_get<Participant>(participants, account, jid);
        if (participant != null) return participant.model;

        var model = new ViewModel.AvatarPictureModel() { tiles = new GLib.ListStore(typeof(ViewModel.AvatarPictureTileModel)) };
        participant = new Participant((obj) => {
            Participant? p = map_get<Participant>(participants, account, jid);
            if (p != null && (Object) p.model == obj) remove_participant(p);
        });
        participant.model = model;
        participant.conversation = conversation;
        participant.jid = jid;
        ((GLib.ListStore) model.tiles).append(participant.tile);
        map_set<Participant>(participants, account, jid, participant);
        index_add(participants_by_room, account, conversation.counterpart.bare_jid, jid);
        model.weak_ref(participant.on_model_finalized);

        update_participant(participant);
        return model;
    }

    public static ViewModel.AvatarPictureModel get_model_for_text(string text) {
        var store = new GLib.ListStore(typeof(ViewModel.AvatarPictureTileModel));
        store.append(new ViewModel.AvatarPictureTileModel() {
            display_text = text.get_char(0).toupper().to_string(),
            background_color = Gdk.RGBA() { red = 0.5f, green = 0.5f, blue = 0.5f, alpha = 1.0f }
        });
        return new ViewModel.AvatarPictureModel() { tiles = store };
    }

    private void remove_participant(Participant participant) {
        Account account = participant.conversation.account;
        index_avatar_jids(participant, false);
        index_remove(participants_by_room, account, participant.conversation.counterpart.bare_jid, participant.jid);
        map_unset<Participant>(participants, account, participant.jid);
    }

    private void update_participant(Participant participant) {
        Account account = participant.conversation.account;
        Jid jid = participant.jid;

        index_avatar_jids(participant, false);
        participant.primary_avatar_jid = jid;
        participant.secondary_avatar_jid = null;
        string color_id = jid.to_string();
        Jid? real_jid = muc_manager.get_real_jid(jid, account);
        if (real_jid != null && muc_manager.is_private_room(account, participant.conversation.counterpart.bare_jid)) {
            participant.secondary_avatar_jid = jid;
            participant.primary_avatar_jid = real_jid.bare_jid;
            color_id = participant.primary_avatar_jid.to_string();
        } else if (jid.resourcepart != null) {
            color_id = jid.resourcepart.to_string();
        }
        index_avatar_jids(participant, true);

        float[] rgbf = Xep.ConsistentColor.string_to_rgbf(color_id);
        participant.tile.background_color = Gdk.RGBA() { red = rgbf[0], green = rgbf[1], blue = rgbf[2], alpha = 1.0f};
        update_participant_display_text(participant);
        update_tile_avatar(participant.tile, account, participant.primary_avatar_jid, participant.secondary_avatar_jid);
    }

    private void update_contact_display_text(Contact contact) {
        string display = Util.get_real_display_name(stream_interactor, contact.account, contact.jid) ?? contact.jid.to_string();
        contact.tile.display_text = display.get_char(0).toupper().to_string();
    }

    private void update_participant_display_text(Participant participant) {
        string display = Util.get_participant_display_name(stream_interactor, participant.conversation, participant.jid);
        participant.tile.display_text = display.get_char(0).toupper().to_string();
    }

    private void update_tile_avatar(ViewModel.AvatarPictureTileModel tile, Account account, Jid primary_avatar_jid, Jid? secondary_avatar_jid) {
        File? file = avatar_manager.get_avatar_file(account, primary_avatar_jid);
        if (file == null && secondary_avatar_jid != null) {
            file = avatar_manager.get_avatar_file(account, secondary_avatar_jid);
        }
        if (file != null) {
            tile.image_file = file;
        } else if (!avatar_manager.has_avatar(account, primary_avatar_jid)
                && (secondary_avatar_jid == null || !avatar_manager.has_avatar(account, secondary_avatar_jid))) {
            tile.image_file = null;
        }
    }

    private void update_groupchat(Groupchat groupchat) {
        Conversation conversation = groupchat.conversation;
        Account account = conversation.account;
        Jid room = conversation.counterpart;
        var new_participants = new Gee.ArrayList<ViewModel.AvatarPictureModel>();
        Object[] items = {};
        if (avatar_manager.has_avatar(account, room)) {
            File? file = avatar_manager.get_avatar_file(account, room);
            if (file != null) {
                groupchat.room_tile.image_file = file;
            }
            items += groupchat.room_tile;
        } else {
            groupchat.room_tile.image_file = null;
            Gee.List<Jid>? occupants = muc_manager.get_other_offline_members(room, account);
            if (occupants != null && !occupants.is_empty && muc_manager.is_private_room(account, room)) {
                int count = occupants.size > 4 ? 3 : occupants.size;
                for (int i = 0; i < count; i++) {
                    ViewModel.AvatarPictureModel participant = get_model_for_jid(account, occupants[i]);
                    new_participants.add(participant);
                    items += participant.tiles.get_item(0);
                }
                if (occupants.size > 4) {
                    items += Groupchat.MORE_TILE;
                }
            } else {
                items += groupchat.room_tile;
            }
        }
        groupchat.participants = new_participants;

        GLib.ListStore store = (GLib.ListStore) groupchat.model.tiles;
        bool changed = store.get_n_items() != items.length;
        for (int i = 0; !changed && i < items.length; i++) {
            if (store.get_item(i) != items[i]) changed = true;
        }
        if (changed) {
            store.splice(0, store.get_n_items(), items);
        }
    }

    private void on_received_avatar(Jid jid, Account account) {
        Contact? contact = map_get<Contact>(contacts, account, jid);
        if (contact != null) update_tile_avatar(contact.tile, account, contact.jid, null);
        foreach (Participant participant in get_participants(participants_by_avatar_jid, account, jid)) {
            update_tile_avatar(participant.tile, account, participant.primary_avatar_jid, participant.secondary_avatar_jid);
        }
        Groupchat? groupchat = map_get<Groupchat>(groupchats, account, jid);
        if (groupchat != null) update_groupchat(groupchat);
    }

    private void on_roster_updated(Account account, Jid jid) {
        Contact? contact = map_get<Contact>(contacts, account, jid.bare_jid);
        if (contact != null) update_contact_display_text(contact);
    }

    private void on_room_updated(Account account, Jid room) {
        foreach (Participant participant in get_participants(participants_by_room, account, room.bare_jid)) {
            update_participant(participant);
        }
        Groupchat? groupchat = map_get<Groupchat>(groupchats, account, room.bare_jid);
        if (groupchat != null) update_groupchat(groupchat);
    }

    private void index_avatar_jids(Participant participant, bool add) {
        if (participant.primary_avatar_jid == null) return;
        Account account = participant.conversation.account;
        foreach (Jid avatar_jid in new Jid[] { participant.primary_avatar_jid, participant.secondary_avatar_jid }) {
            if (avatar_jid == null) continue;
            if (add) {
                index_add(participants_by_avatar_jid, account, avatar_jid, participant.jid);
            } else {
                index_remove(participants_by_avatar_jid, account, avatar_jid, participant.jid);
            }
        }
    }

    private Gee.List<Participant> get_participants(Gee.HashMap<Account, Gee.HashMap<Jid, Gee.HashSet<Jid>>> index, Account account, Jid index_jid) {
        var list = new Gee.ArrayList<Participant>();
        Gee.HashSet<Jid>? jids = map_get<Gee.HashSet<Jid>>(index, account, index_jid);
        if (jids == null) return list;
        foreach (Jid jid in jids) {
            Participant? participant = map_get<Participant>(participants, account, jid);
            if (participant != null) list.add(participant);
        }
        return list;
    }

    private static void index_add(Gee.HashMap<Account, Gee.HashMap<Jid, Gee.HashSet<Jid>>> index, Account account, Jid index_jid, Jid participant) {
        Gee.HashSet<Jid>? jids = map_get<Gee.HashSet<Jid>>(index, account, index_jid);
        if (jids == null) {
            jids = new Gee.HashSet<Jid>(Jid.hash_func, Jid.equals_func);
            map_set<Gee.HashSet<Jid>>(index, account, index_jid, jids);
        }
        jids.add(participant);
    }

    private static void index_remove(Gee.HashMap<Account, Gee.HashMap<Jid, Gee.HashSet<Jid>>> index, Account account, Jid index_jid, Jid participant) {
        Gee.HashSet<Jid>? jids = map_get<Gee.HashSet<Jid>>(index, account, index_jid);
        if (jids == null) return;
        jids.remove(participant);
        if (jids.is_empty) map_unset<Gee.HashSet<Jid>>(index, account, index_jid);
    }

    private static V? map_get<V>(Gee.HashMap<Account, Gee.HashMap<Jid, V>> map, Account account, Jid jid) {
        if (!map.has_key(account)) return null;
        return map[account][jid];
    }

    private static void map_set<V>(Gee.HashMap<Account, Gee.HashMap<Jid, V>> map, Account account, Jid jid, V value) {
        if (!map.has_key(account)) {
            map[account] = new Gee.HashMap<Jid, V>(Jid.hash_func, Jid.equals_func);
        }
        map[account][jid] = value;
    }

    private static void map_unset<V>(Gee.HashMap<Account, Gee.HashMap<Jid, V>> map, Account account, Jid jid) {
        if (!map.has_key(account)) return;
        map[account].unset(jid);
        if (map[account].is_empty) map.unset(account);
    }
}

public class Dino.Ui.ViewModel.AvatarPictureTileModel : Object {
    public string display_text { get; set; }
    public Gdk.RGBA background_color { get; set; }
    public Gdk.Paintable? paintable { get; private set; }

    private File? _image_file;

    [CCode (notify = false)]
    public File? image_file {
        get {
            return _image_file;
        }
        set {
            if (_image_file == value) return;
            if (_image_file != null && value != null && _image_file.equal(value)) return;
            _image_file = value;
            if (value != null) {
                if (!(paintable is LazyPaintable)) paintable = new LazyPaintable()
                    .set_initial_color(Gdk.RGBA() { red = 0.0f, green=0.0f, blue=0.0f, alpha=0.0f});
                ((LazyPaintable)paintable).set_loader_for_texture_file(value);
            } else {
                paintable = null;
            }
            notify_property("image-file");
        }
    }
}

public class Dino.Ui.ViewModel.AvatarPictureModel : Object {
    public ListModel tiles { get; set; }
}

public class Dino.Ui.CompatAvatarDrawer {
    public float radius_percent { get; set; default = 0.2f; }
    public ViewModel.AvatarPictureModel? model { get; set; }
    public int height_request { get; set; default = 35; }
    public int width_request { get; set; default = 35; }
    public string font_family { get; set; default = "Sans"; }

    public Cairo.ImageSurface draw_image_surface() {
        Cairo.ImageSurface surface = new Cairo.ImageSurface(Cairo.Format.ARGB32, width_request, height_request);
        draw_on_context(new Cairo.Context(surface));
        return surface;
    }

    public void draw_on_context(Cairo.Context ctx) {
        double radius = (width_request + height_request) * 0.25f * radius_percent;
        double degrees = Math.PI / 180.0;
        ctx.new_sub_path();
        ctx.arc(width_request - radius, radius, radius, -90 * degrees, 0 * degrees);
        ctx.arc(width_request - radius, height_request - radius, radius, 0 * degrees, 90 * degrees);
        ctx.arc(radius, height_request - radius, radius, 90 * degrees, 180 * degrees);
        ctx.arc(radius, radius, radius, 180 * degrees, 270 * degrees);
        ctx.close_path();
        ctx.clip();

        if (this.model.tiles.get_n_items() == 4) {
            Cairo.Surface buffer = new Cairo.Surface.similar(ctx.get_target(), Cairo.Content.COLOR_ALPHA, width_request, height_request);
            Cairo.Context bufctx = new Cairo.Context(buffer);
            bufctx.scale(0.5, 0.5);
            bufctx.set_source_surface(sub_surface_idx(ctx, 0, width_request - 1, height_request - 1, 2), 0, 0);
            bufctx.paint();
            bufctx.set_source_surface(sub_surface_idx(ctx, 1, width_request - 1, height_request - 1, 2), width_request + 1, 0);
            bufctx.paint();
            bufctx.set_source_surface(sub_surface_idx(ctx, 2, width_request - 1, height_request - 1, 2), 0, height_request + 1);
            bufctx.paint();
            bufctx.set_source_surface(sub_surface_idx(ctx, 3, width_request - 1, height_request - 1, 2), width_request + 1, height_request + 1);
            bufctx.paint();

            ctx.set_source_surface(buffer, 0, 0);
            ctx.paint();
        } else if (this.model.tiles.get_n_items() == 3) {
            Cairo.Surface buffer = new Cairo.Surface.similar(ctx.get_target(), Cairo.Content.COLOR_ALPHA, width_request, height_request);
            Cairo.Context bufctx = new Cairo.Context(buffer);
            bufctx.scale(0.5, 0.5);
            bufctx.set_source_surface(sub_surface_idx(ctx, 0, width_request - 1, height_request - 1, 2), 0, 0);
            bufctx.paint();
            bufctx.set_source_surface(sub_surface_idx(ctx, 1, width_request - 1, height_request * 2, 2), width_request + 1, 0);
            bufctx.paint();
            bufctx.set_source_surface(sub_surface_idx(ctx, 2, width_request - 1, height_request - 1, 2), 0, width_request + 1);
            bufctx.paint();

            ctx.set_source_surface(buffer, 0, 0);
            ctx.paint();
        } else if (this.model.tiles.get_n_items() == 2) {
            Cairo.Surface buffer = new Cairo.Surface.similar(ctx.get_target(), Cairo.Content.COLOR_ALPHA, width_request, height_request);
            Cairo.Context bufctx = new Cairo.Context(buffer);
            bufctx.scale(0.5, 0.5);
            bufctx.set_source_surface(sub_surface_idx(ctx, 0, width_request - 1, height_request * 2, 2), 0, 0);
            bufctx.paint();
            bufctx.set_source_surface(sub_surface_idx(ctx, 1, width_request - 1, height_request * 2, 2), width_request + 1, 0);
            bufctx.paint();

            ctx.set_source_surface(buffer, 0, 0);
            ctx.paint();
        } else if (this.model.tiles.get_n_items() == 1) {
            ctx.set_source_surface(sub_surface_idx(ctx, 0, width_request, height_request, 1), 0, 0);
            ctx.paint();
        } else if (this.model.tiles.get_n_items() == 0) {
            ctx.set_source_surface(sub_surface_idx(ctx, -1, width_request, height_request, 1), 0, 0);
            ctx.paint();
        }
        ctx.set_source_rgb(0, 0, 0);
    }

    private Cairo.Surface sub_surface_idx(Cairo.Context ctx, int idx, int width, int height, int font_factor = 1) {
        ViewModel.AvatarPictureTileModel? tile = idx >= 0 ? (ViewModel.AvatarPictureTileModel) this.model.tiles.get_item(idx) : null;
        Cairo.ImageSurface? avatar = null;
        if (tile != null && tile.image_file != null) {
            try {
                avatar = load_image_surface(tile.image_file);
            } catch (Error e) {
                warning("Failed loading avatar %s: %s", tile.image_file.get_path(), e.message);
            }
        }
        string? name = tile != null ? tile.display_text : "";
        Gdk.RGBA hex_color = tile != null ? tile.background_color : Gdk.RGBA() { red=0.5f, green=0.5f, blue=0.5f, alpha=1.0f };
        return sub_surface(ctx, font_family, avatar, name, hex_color, width, height, font_factor);
    }

    private static Cairo.ImageSurface load_image_surface(File file) throws Error {
        bool little_endian = ByteOrder.HOST == ByteOrder.LITTLE_ENDIAN;
        Gly.MemoryFormat memory_format = little_endian ? Gly.MemoryFormat.B8G8R8A8_PREMULTIPLIED : Gly.MemoryFormat.A8R8G8B8_PREMULTIPLIED;

        var loader = new Gly.Loader(file);
        loader.set_accepted_memory_formats(little_endian ? Gly.MemoryFormatSelection.B8G8R8A8_PREMULTIPLIED : Gly.MemoryFormatSelection.A8R8G8B8_PREMULTIPLIED);
        Gly.Frame frame = loader.load().next_frame();
        if (frame.get_memory_format() != memory_format) {
            throw new IOError.NOT_SUPPORTED("Unexpected memory format %s", frame.get_memory_format().to_string());
        }

        int width = (int) frame.get_width();
        int height = (int) frame.get_height();
        uint32 src_stride = frame.get_stride();
        unowned uint8[] src = frame.get_buf_bytes().get_data();

        var surface = new Cairo.ImageSurface(Cairo.Format.ARGB32, width, height);
        surface.flush();
        int dst_stride = surface.get_stride();
        unowned uint8[] dst = surface.get_data();
        for (int y = 0; y < height; y++) {
            Memory.copy((uint8*)dst + y * dst_stride, (uint8*)src + y * src_stride, width * 4);
        }
        surface.mark_dirty();
        return surface;
    }

    private static Cairo.Surface sub_surface(Cairo.Context ctx, string font_family, Cairo.ImageSurface? avatar, string? name, Gdk.RGBA background_color, int width, int height, int font_factor = 1) {
        Cairo.Surface buffer = new Cairo.Surface.similar(ctx.get_target(), Cairo.Content.COLOR_ALPHA, width, height);
        Cairo.Context bufctx = new Cairo.Context(buffer);
        if (avatar == null) {
            Gdk.cairo_set_source_rgba(bufctx, background_color);
            bufctx.rectangle(0, 0, width, height);
            bufctx.fill();

            string text = name == null ? "…" : name.get_char(0).toupper().to_string();
            bufctx.select_font_face(font_family, Cairo.FontSlant.NORMAL, Cairo.FontWeight.NORMAL);
            bufctx.set_font_size(width / font_factor < 40 ? font_factor * 17 : font_factor * 25);
            Cairo.TextExtents extents;
            bufctx.text_extents(text, out extents);
            double x_pos = width/2 - (extents.width/2 + extents.x_bearing);
            double y_pos = height/2 - (extents.height/2 + extents.y_bearing);
            bufctx.move_to(x_pos, y_pos);
            bufctx.set_source_rgba(1, 1, 1, 1);
            bufctx.show_text(text);
        } else {
            double w_scale = (double) width / avatar.get_width();
            double h_scale = (double) height / avatar.get_height();
            double scale = double.max(w_scale, h_scale);
            bufctx.scale(scale, scale);

            double x_off = 0, y_off = 0;
            if (scale == h_scale) {
                x_off = (width / scale - avatar.get_width()) / 2.0;
            } else {
                y_off = (height / scale - avatar.get_height()) / 2.0;
            }

            bufctx.set_source_surface(avatar, x_off, y_off);
            bufctx.get_source().set_filter(Cairo.Filter.BEST);
            bufctx.paint();
        }
        return buffer;
    }
}

public class Dino.Ui.AvatarPicture : Gtk.Widget {
    public float radius_percent { get; set; default = 0.2f; }
    public ViewModel.AvatarPictureModel? model { get; set; }
    private Gee.List<Tile> tiles = new Gee.ArrayList<Tile>();

    private ViewModel.AvatarPictureModel? old_model;
    private ulong model_tiles_items_changed_handler;

    construct {
        height_request = 35;
        width_request = 35;
        set_css_name("picture");
        add_css_class("avatar");
        notify["radius-percent"].connect(queue_draw);
        notify["model"].connect(on_model_changed);
        check_widget_leak(this);
    }

    private void on_model_changed() {
        if (old_model != null) {
            old_model.tiles.disconnect(model_tiles_items_changed_handler);
        }
        foreach (Tile tile in tiles) {
            tile.unparent();
            tile.dispose();
        }
        tiles.clear();
        old_model = model;
        if (model != null) {
            model_tiles_items_changed_handler = model.tiles.items_changed.connect(on_model_items_changed);
            for(int i = 0; i < model.tiles.get_n_items(); i++) {
                Tile tile = new Tile();
                tile.model = model.tiles.get_item(i) as ViewModel.AvatarPictureTileModel;
                tile.insert_after(this, tiles.is_empty ? null : tiles.last());
                tiles.add(tile);
            }
        }
    }

    private void on_model_items_changed(uint position, uint removed, uint added) {
        while (removed > 0) {
            Tile old = tiles.remove_at((int) position);
            old.unparent();
            old.dispose();
            removed--;
        }
        while (added > 0) {
            Tile tile = new Tile();
            tile.model = model.tiles.get_item(position) as ViewModel.AvatarPictureTileModel;
            tile.insert_after(this, position == 0 ? null : tiles[(int) position - 1]);
            tiles.insert((int) position, tile);
            position++;
            added--;
        }
        queue_allocate();
    }

    public override void measure(Orientation orientation, int for_size, out int minimum, out int natural, out int minimum_baseline, out int natural_baseline) {
        minimum_baseline = natural_baseline = -1;
        if (orientation == Orientation.HORIZONTAL) {
            minimum = natural = width_request;
        } else {
            minimum = natural = height_request;
        }
    }

    public override void size_allocate(int width, int height, int baseline) {
        int half_width_size = width / 2;
        int half_height_size = height / 2;
        int half_width_offset = (width % 2 == 0) ? half_width_size : half_width_size + 1;
        int half_height_offset = (height % 2 == 0) ? half_height_size : half_height_size + 1;
        if (tiles.size == 1) {
            tiles[0].allocate(width, height, baseline, null);
        } else if (tiles.size == 2) {
            tiles[0].allocate_size(Allocation() { x = 0, y = 0, width = half_width_size, height = height }, baseline);
            tiles[1].allocate_size(Allocation() { x = half_width_offset, y = 0, width = half_width_size, height = height }, baseline);
        } else if (tiles.size == 3) {
            tiles[0].allocate_size(Allocation() { x = 0, y = 0, width = half_width_size, height = height }, baseline);
            tiles[1].allocate_size(Allocation() { x = half_width_offset, y = 0, width = half_width_size, height = half_height_size }, baseline);
            tiles[2].allocate_size(Allocation() { x = half_width_offset, y = half_height_offset, width = half_width_size, height = half_height_size }, baseline);
        } else if (tiles.size == 4) {
            tiles[0].allocate_size(Allocation() { x = 0, y = 0, width = half_width_size, height = half_height_size }, baseline);
            tiles[1].allocate_size(Allocation() { x = half_width_offset, y = 0, width = half_width_size, height = half_height_size }, baseline);
            tiles[2].allocate_size(Allocation() { x = 0, y = half_height_offset, width = half_width_size, height = half_height_size }, baseline);
            tiles[3].allocate_size(Allocation() { x = half_width_offset, y = half_height_offset, width = half_width_size, height = half_height_size }, baseline);
        }
    }

    public override SizeRequestMode get_request_mode() {
        return SizeRequestMode.CONSTANT_SIZE;
    }

    public override void snapshot(Gtk.Snapshot snapshot) {
        Graphene.Rect bounds = Graphene.Rect();
        bounds.init(0, 0, get_width(), get_height());
        Gsk.RoundedRect rounded_rect = Gsk.RoundedRect();
        rounded_rect.init_from_rect(bounds, (get_width() + get_height()) * 0.25f * radius_percent);
        snapshot.push_rounded_clip(rounded_rect);
        base.snapshot(snapshot);
        snapshot.pop();
    }

    public override void dispose() {
        model = null;
        on_model_changed();
        base.dispose();
    }

    private class Tile : Gtk.Widget {
        public ViewModel.AvatarPictureTileModel? model { get; set; }
        public Gdk.RGBA background_color { get; set; default = Gdk.RGBA(){ red = 1.0f, green = 1.0f, blue = 1.0f, alpha = 0.0f }; }
        public string display_text { get { return label.get_text(); } set { label.set_text(value); } }
        public Gdk.Paintable? paintable {
            set {
                picture.paintable = value;
            }
        }

        private Binding? background_color_binding;
        private Binding? display_text_binding;
        private Binding? paintable_binding;

        private Label label = new Label("");
        private Picture picture = new Picture();

        construct {
            label.insert_after(this, null);
            label.attributes = new Pango.AttrList();
            label.attributes.insert(Pango.attr_foreground_new(uint16.MAX, uint16.MAX, uint16.MAX));
            picture.content_fit = Gtk.ContentFit.COVER;
            picture.insert_after(this, label);
            this.notify["model"].connect(on_model_changed);
            check_widget_leak(this);
        }

        private void on_model_changed() {
            if (background_color_binding != null) background_color_binding.unbind();
            if (display_text_binding != null) display_text_binding.unbind();
            if (paintable_binding != null) paintable_binding.unbind();
            if (model != null) {
                background_color_binding = model.bind_property("background-color", this, "background-color", BindingFlags.SYNC_CREATE);
                display_text_binding = model.bind_property("display-text", this, "display-text", BindingFlags.SYNC_CREATE);
                paintable_binding = model.bind_property("paintable", this, "paintable", BindingFlags.SYNC_CREATE);
            } else {
                background_color_binding = null;
                display_text_binding = null;
                paintable_binding = null;
            }
        }

        public override void dispose() {
            if (background_color_binding != null) background_color_binding.unbind();
            if (display_text_binding != null) display_text_binding.unbind();
            if (paintable_binding != null) paintable_binding.unbind();
            background_color_binding = null;
            display_text_binding = null;
            paintable_binding = null;
            label.unparent();
            picture.unparent();
            base.dispose();
        }

        public override void size_allocate(int width, int height, int baseline) {
            int min, nat, bl_min, bl_nat;
            picture.measure(Orientation.HORIZONTAL, -1, out min, out nat, out bl_min, out bl_nat);
            if (nat > 0) {
                picture.allocate(width, height, baseline, null);
                label.visible = false;
            } else {
                picture.allocate(0, 0, 0, null);
                label.attributes = new Pango.AttrList();
                label.attributes.insert(Pango.attr_foreground_new(uint16.MAX, uint16.MAX, uint16.MAX));
                label.attributes.insert(Pango.attr_scale_new(double.min((double)width, (double)height) * 0.05));
                label.margin_bottom = height/40;
                label.visible = true;
                label.allocate(width, height, baseline, null);
            }
        }

        public override void snapshot(Gtk.Snapshot snapshot) {
            if (label.visible) {
                Graphene.Rect bounds = Graphene.Rect();
                bounds.init(0, 0, get_width(), get_height());
                snapshot.append_node(new Gsk.ColorNode(background_color, bounds));
            }
            base.snapshot(snapshot);
        }
    }
}
