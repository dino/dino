using Dino.Entities;
using Xmpp;
using Xmpp.Xep;
using Gee;
using Gtk;

namespace Dino.Ui.ConversationDetails {

    [GtkTemplate (ui = "/im/dino/Dino/conversation_details.ui")]
    public class Dialog : Adw.Dialog {
        [GtkChild] public unowned Stack stack;
        [GtkChild] public unowned Box about_box;
        [GtkChild] public unowned Button pin_button;
        [GtkChild] public unowned Adw.ButtonContent pin_button_content;
        [GtkChild] public unowned MenuButton block_button;
        [GtkChild] public unowned Adw.ButtonContent block_button_content;
        [GtkChild] public unowned Button notification_button_toggle;
        [GtkChild] public unowned Adw.ButtonContent notification_button_toggle_content;
        [GtkChild] public unowned MenuButton notification_button_menu;
        [GtkChild] public unowned Adw.ButtonContent notification_button_menu_content;
        [GtkChild] public unowned Adw.SplitButton notification_button_split;
        [GtkChild] public unowned Adw.ButtonContent notification_button_split_content;

        [GtkChild] public unowned ViewModel.ConversationDetails model { get; }

        public StackPage? encryption_stack_page = null;
        public Box? encryption_box = null;

        public StackPage? room_config_stack_page = null;
        public Box? room_config_box = null;

        public StackPage? member_stack_page = null;
        public Adw.Bin? member_box = null;

        private SimpleAction block_action = new SimpleAction.stateful("block", VariantType.INT32, new Variant.int32(ViewModel.ConversationDetails.BlockState.UNBLOCK));

        class construct {
            install_action("notification.on", null, (widget, action_name) => { ((Dialog) widget).model.notification_changed(ViewModel.ConversationDetails.NotificationSetting.ON); } );
            install_action("notification.off", null, (widget, action_name) => { ((Dialog) widget).model.notification_changed(ViewModel.ConversationDetails.NotificationSetting.OFF); } );
            install_action("notification.highlight", null, (widget, action_name) => { ((Dialog) widget).model.notification_changed(ViewModel.ConversationDetails.NotificationSetting.HIGHLIGHT); } );
            install_action("notification.default", null, (widget, action_name) => { ((Dialog) widget).model.notification_changed(ViewModel.ConversationDetails.NotificationSetting.DEFAULT); } );
        }

        construct {
            pin_button.clicked.connect(() => { model.pin_changed(); });
            notification_button_toggle.clicked.connect(() => { model.notification_flipped(); });
            notification_button_split.clicked.connect(() => { model.notification_flipped(); });

            model.notify["pinned"].connect(update_pinned_button);
            model.notify["blocked"].connect(update_blocked_button);
            model.notify["notification"].connect(update_notification_button);
            model.notify["notification"].connect(update_notification_button_state);
            model.notify["notification-options"].connect(update_notification_button_visibility);
            model.notify["notification-is-default"].connect(update_notification_button_visibility);

            model.about_rows.items_changed.connect(populate_about_tab);
            model.settings_rows.items_changed.connect(populate_about_tab);
            // TODO add_room_configuration_tab_element gets called even after the window is closed
            model.notify["room-configuration-rows"].connect(add_room_configuration_tab_element);
            model.notify["show-members-tab"].connect(create_members);

            // Create block action
            SimpleActionGroup block_action_group = new SimpleActionGroup();
            block_action = new SimpleAction.stateful("block", VariantType.INT32, new Variant.int32(0));
            block_action.activate.connect((parameter) => {
                block_action.set_state(parameter);
                model.block_changed((ViewModel.ConversationDetails.BlockState) parameter.get_int32());
            });
            block_action_group.insert(block_action);
            this.insert_action_group("block", block_action_group);

            // Create block menu model
            Menu block_menu_model = new Menu();
            string[] menu_labels = new string[] { _("Block user"), _("Block entire domain"), _("Unblock") };
            ViewModel.ConversationDetails.BlockState[] menu_states = new ViewModel.ConversationDetails.BlockState[] { ViewModel.ConversationDetails.BlockState.USER, ViewModel.ConversationDetails.BlockState.DOMAIN, ViewModel.ConversationDetails.BlockState.UNBLOCK };
            for (int i = 0; i < menu_labels.length; i++) {
                MenuItem item = new MenuItem(menu_labels[i], null);
                item.set_action_and_target_value("block.block", new Variant.int32(menu_states[i]));
                block_menu_model.append_item(item);
            }
            block_button.menu_model = block_menu_model;

            // TODO: replace with putting buttons in new line on small screens
            notification_button_menu_content.can_shrink = true;

            update_blocked_button();

            check_widget_leak(this);
        }

        private void update_pinned_button() {
            pin_button_content.icon_name = "dino-view-pin-symbolic";
            pin_button_content.label = model.pinned ? _("Pinned") : _("Pin");
            if (model.pinned) {
                pin_button.add_css_class("accent");
            } else {
                pin_button.remove_css_class("accent");
            }
        }

        private void update_blocked_button() {
            switch (model.blocked) {
                case USER:
                    block_button_content.label = _("Blocked");
                    block_button.add_css_class("error");
                    break;
                case DOMAIN:
                    block_button_content.label = _("Domain blocked");
                    block_button.add_css_class("error");
                    break;
                case UNBLOCK:
                    block_button_content.label = _("Block");
                    block_button.remove_css_class("error");
                    break;
            }

            block_action.set_state(new Variant.int32(model.blocked));
        }

        private void update_notification_button() {
            string icon_name = model.notification == OFF ?
                    "dino-bell-large-none-symbolic" : "dino-bell-large-symbolic";
            notification_button_toggle_content.icon_name = icon_name;
            notification_button_split_content.icon_name = icon_name;
            notification_button_menu_content.icon_name = icon_name;
        }

        private void update_notification_button_state() {
            switch (model.notification) {
                case ON:
                    notification_button_toggle_content.label = _("Mute");
                    notification_button_split_content.label = _("Mute");
                    notification_button_menu_content.label = _("Notifications enabled");
                    break;
                case HIGHLIGHT:
                    notification_button_menu_content.label = _("Notifications for mentions");
                    break;
                case OFF:
                    notification_button_toggle_content.label = _("Muted");
                    notification_button_split_content.label = _("Muted");
                    notification_button_menu_content.label = _("Notifications disabled");
                    break;
            }
        }

        private void update_notification_button_visibility() {
            notification_button_toggle.visible = notification_button_menu.visible = notification_button_split.visible = false;

            if (model.notification_options == ON_OFF) {
                if (model.notification_is_default) {
                    notification_button_toggle.visible = true;
                } else {
                    notification_button_split.visible = true;
                }
            } else {
                notification_button_menu.visible = true;
            }
        }

        class MembersFilter : Filter {
            public string search_string { get; set; default=""; }

            public override Gtk.FilterMatch get_strictness () {
                return FilterMatch.SOME;
            }

            public override bool match (GLib.Object? item) {
                Ui.ViewModel.ConferenceMemberListRow model = (Ui.ViewModel.ConferenceMemberListRow) item;
                return model.name.down().contains(search_string.down()) || model.jid.down().contains(search_string.down());
            }
        }

        private void create_members() {
            if (!model.show_members_tab) return;

            var search_filter = new MembersFilter();
            var filter_model = new FilterListModel(model.members, search_filter);
            filter_model.set_filter(search_filter);
            var selection_model = new NoSelection(filter_model);

//            var item_factory = new BuilderListItemFactory.from_resource(null, "/im/dino/Dino/muc_member_list_row.ui");

            SignalListItemFactory item_factory = new SignalListItemFactory();
            item_factory.setup.connect((obj) => {
                ListItem list_item = (ListItem) obj;
                MemberListItem view = new MemberListItem();
                list_item.child = view;

                var privilege_action = new SimpleAction.stateful("privilege", VariantType.INT32, new Variant.int32(0));
                privilege_action.activate.connect((variant) => {
                    Ui.ViewModel.ConferenceMemberListRow model = (Ui.ViewModel.ConferenceMemberListRow) list_item.get_item();
                    model.member_affiliation_changed((Muc.Affiliation) variant.get_int32());
                });

                var pm_action = new SimpleAction("private-message", null);
                pm_action.activate.connect(() => {
                    Ui.ViewModel.ConferenceMemberListRow model = (Ui.ViewModel.ConferenceMemberListRow) list_item.get_item();
                    model.private_message_started();
                });

                var give_membership_action = new SimpleAction("give_membership", null);
                give_membership_action.activate.connect(() => {
                    Ui.ViewModel.ConferenceMemberListRow model = (Ui.ViewModel.ConferenceMemberListRow) list_item.get_item();
                    model.member_affiliation_changed(Muc.Affiliation.MEMBER);
                });

                var revoke_membership_action = new SimpleAction("revoke_membership", null);
                revoke_membership_action.activate.connect(() => {
                    Ui.ViewModel.ConferenceMemberListRow model = (Ui.ViewModel.ConferenceMemberListRow) list_item.get_item();
                    model.member_affiliation_changed(Muc.Affiliation.NONE);
                });

                var ban_action = new SimpleAction("ban", null);
                ban_action.activate.connect(() => {
                    Ui.ViewModel.ConferenceMemberListRow model = (Ui.ViewModel.ConferenceMemberListRow) list_item.get_item();
                    model.ban();
                });

                // TODO test this
                /*
                var list_item_expr = new ObjectExpression(list_item);
                var model_expr = new PropertyExpression(typeof(ListItem), list_item_expr, "item");
                var show_change_privileges_expr = new PropertyExpression(typeof(Ui.ViewModel.ConferenceMemberListRow), model_expr, "show-change-privileges");
                show_change_privileges_expr.bind(privilege_action, "enabled", null);
                */

                SimpleActionGroup action_group = new SimpleActionGroup();
                action_group.add_action(privilege_action);
                action_group.add_action(pm_action);
                action_group.add_action(give_membership_action);
                action_group.add_action(revoke_membership_action);
                action_group.add_action(ban_action);
                view.menu_button.insert_action_group("muc_member", action_group);
                list_item.set_data<SimpleActionGroup>("member_action_group", action_group);
            });
            item_factory.bind.connect((obj) => {
                ListItem list_item = (ListItem) obj;
                Ui.ViewModel.ConferenceMemberListRow model = (Ui.ViewModel.ConferenceMemberListRow) list_item.get_item();
                MemberListItem view = (MemberListItem) list_item.child;

                view.model = model;

                SimpleActionGroup action_group = list_item.get_data<SimpleActionGroup>("member_action_group");

                var bindings = new ArrayList<Binding>();
                bindings.add(model.bind_property("affiliation", action_group.lookup("privilege"), "state", BindingFlags.SYNC_CREATE, (_, from, ref to) => {
                    to = new Variant.int32((int) (Muc.Affiliation) from);
                    return true;
                }));
                bindings.add(model.bind_property("show-change-privileges", action_group.lookup("privilege"), "enabled", BindingFlags.SYNC_CREATE));
                bindings.add(model.bind_property("show-grant-membership", action_group.lookup("give_membership"), "enabled", BindingFlags.SYNC_CREATE));
                bindings.add(model.bind_property("show-revoke-membership", action_group.lookup("revoke_membership"), "enabled", BindingFlags.SYNC_CREATE));
                bindings.add(model.bind_property("show-ban", action_group.lookup("ban"), "enabled", BindingFlags.SYNC_CREATE));

                list_item.set_data<ArrayList<Binding>>("bindings", bindings);
            });
            item_factory.unbind.connect((obj) => {
                ListItem list_item = (ListItem) obj;
                var bindings = list_item.steal_data<ArrayList<Binding>>("bindings");
                if (bindings != null) {
                    foreach (Binding binding in bindings) {
                        binding.unbind();
                    }
                }
            });

            var list_box = new ListView(selection_model, item_factory) { valign=Align.START };
            list_box.add_css_class("card");

            var scrolled_window = new ScrolledWindow() { vexpand = true };
            scrolled_window.set_child(list_box);

            Box box = new Box(Orientation.VERTICAL, 12) { margin_bottom=12 };
            SearchEntry search_entry = new SearchEntry() { placeholder_text = _("Search members") };
            search_entry.changed.connect(() => {
                search_filter.search_string = search_entry.text;
                search_filter.changed(FilterChange.DIFFERENT);
            });
            box.append(search_entry);
            box.append(scrolled_window);

            add_members_tab_element(box);
        }

        private void populate_about_tab() {
            var widget = about_box.get_first_child();
            while (widget != null) {
                about_box.remove(widget);
                widget = about_box.get_first_child();
            }

            if (model.about_rows.get_n_items() > 0) {
                about_box.append(Util.rows_to_preference_group(model.about_rows, _("About")));
            }
            if (model.settings_rows.get_n_items() > 0) {
                about_box.append(Util.rows_to_preference_group(model.settings_rows, _("Settings")));
            }
            if (model.room_configuration_rows != null && model.room_configuration_rows.get_n_items() > 0) {
                add_room_configuration_tab_element();
            }

            if (model.account_jid != null) {
                var account_label = new Label(@"via $(model.account_jid)") { halign=Align.START, margin_start=14, margin_top=4 };
                account_label.add_css_class("dim-label");
                about_box.append(account_label);
            }
        }

        public void add_room_configuration_tab_element() {
            if (model.room_configuration_rows == null || model.room_configuration_rows.get_n_items() == 0) return;

            if (room_config_stack_page == null) {
                room_config_box = new Box(Orientation.VERTICAL, 12) { margin_end = 12, margin_start = 12, margin_top = 18, margin_bottom = 40 };
                var scrolled_window = new ScrolledWindow() { vexpand = true };
                var clamp = new Adw.Clamp();
                clamp.set_child(room_config_box);
                scrolled_window.set_child(clamp);
                room_config_stack_page = stack.add_child(scrolled_window);
                room_config_stack_page.title = _("Room Configuration");
                room_config_stack_page.name = "room_config";
            }
            foreach (Adw.PreferencesGroup preferences_group in Util.rows_to_preference_window_split_at_text(model.room_configuration_rows)) {
                room_config_box.append(preferences_group);
            }
        }

        public void add_encryption_tab_element(Adw.PreferencesGroup preferences_group) {
            if (encryption_stack_page == null) {
                encryption_box = new Box(Orientation.VERTICAL, 12) { margin_end = 12, margin_start = 12, margin_top = 18, margin_bottom = 40 };
                var scrolled_window = new ScrolledWindow() { vexpand = true };
                var clamp = new Adw.Clamp();
                clamp.set_child(encryption_box);
                scrolled_window.set_child(clamp);
                encryption_stack_page = stack.add_child(scrolled_window);
                encryption_stack_page.title = _("Encryption");
                encryption_stack_page.name = "encryption";
            }
            encryption_box.append(preferences_group);
        }

        public void add_members_tab_element(Widget widget) {
            if (member_stack_page == null) {
                member_box = new Adw.Bin() { margin_end = 12, margin_start = 12, margin_top = 18 };
                var clamp = new Adw.Clamp();
                clamp.set_child(member_box);
                member_stack_page = stack.add_child(clamp);
                member_stack_page.title = _("Members");
                member_stack_page.name = "member";
            }
            member_box.set_child(widget);
        }
    }

    [GtkTemplate (ui = "/im/dino/Dino/muc_member_list_row.ui")]
    public class MemberListItem : Gtk.Box {
        [GtkChild] public unowned MenuButton menu_button;

        public Ui.ViewModel.ConferenceMemberListRow model { get; construct set; }
    }
}
