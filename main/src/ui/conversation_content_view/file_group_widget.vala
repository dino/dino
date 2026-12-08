using Gee;
using Gdk;
using Gtk;
using Pango;
using Xmpp;

using Dino.Entities;

namespace Dino.Ui {

    public class FileGroupMetaItem : ConversationSummary.ContentMetaItem {

        private StreamInteractor stream_interactor;
        private FileGroupItem file_group_item;

        public FileGroupMetaItem(ContentItem content_item, StreamInteractor stream_interactor) {
            base(content_item);
            this.stream_interactor = stream_interactor;
            this.file_group_item = content_item as FileGroupItem;
        }

        public override Object? get_widget(Plugins.ConversationItemWidgetInterface outer, Plugins.WidgetType type) {
            var file_transfers = file_group_item.file_group.file_transfers;

            if (file_transfers.size == 1) {
                FileTransfer file_transfer = file_transfers[0];
                FileWidget widget = new FileWidget(file_transfer) { halign = Align.START };
                widget.add_css_class("file-image-widget");
                FileWidgetController widget_controller = new FileWidgetController(widget, file_transfer, stream_interactor);
                return widget;
            } else {
                var image_file_transfers = new ArrayList<FileTransfer>();
                var non_image_file_transfers = new ArrayList<FileTransfer>();

                foreach (var file_transfer in file_transfers) {
                    if (is_file_image(file_transfer)) {
                        image_file_transfers.add(file_transfer);
                    } else {
                        non_image_file_transfers.add(file_transfer);
                    }
                }

                var all_files_box = new Box(Orientation.VERTICAL, 0);

                if (image_file_transfers.size > 0) {
                    if (1 < image_file_transfers.size <= 5) {
                        all_files_box.append(get_image_group_widget(image_file_transfers));
                    } else {
                        FlowBox flow_box = new FlowBox() { halign=Align.START, selection_mode=SelectionMode.NONE };
                        foreach (var file_transfer in image_file_transfers) {
                            var file_image_widget = new FileImageWidget.from_file_transfer(file_transfer, 100);
                            file_image_widget.add_css_class("file-image-widget");
                            flow_box.append(file_image_widget);
                        }
                        all_files_box.append(flow_box);
                    }
                }

                if (non_image_file_transfers.size > 0) {
                    FlowBox flow_box = new FlowBox() { halign=Align.START, selection_mode=SelectionMode.NONE };
                    foreach (var file_transfer in non_image_file_transfers) {
                        FileWidget widget = new FileWidget(file_transfer) { halign = Align.START };
                        widget.add_css_class("file-image-widget");
                        FileWidgetController widget_controller = new FileWidgetController(widget, file_transfer, stream_interactor);
                        flow_box.append(widget);
                    }
                    all_files_box.append(flow_box);
                }

                return all_files_box;
            }
        }

        public override Gee.List<Plugins.MessageAction>? get_item_actions(Plugins.WidgetType type) {
            if ((file_group_item.file_group.file_transfers[0].provider != FileManager.SFS_PROVIDER_ID)) return null;

            Gee.List<Plugins.MessageAction> actions = new ArrayList<Plugins.MessageAction>();

            actions.add(get_reply_action(content_item, file_group_item.conversation, stream_interactor));
            actions.add(get_reaction_action(content_item, file_group_item.conversation, stream_interactor));

            var delete_action = get_delete_action(content_item, file_group_item.conversation, stream_interactor);
            if (delete_action != null) actions.add(delete_action);

            return actions;
        }
    }

    private Box get_image_group_widget(Gee.ArrayList<FileTransfer> file_transfers) {
        if (file_transfers.size == 3) {
            Box box = new Box(Orientation.HORIZONTAL, 4) {
                overflow = Overflow.HIDDEN,
                halign = Align.START
            };
            box.add_css_class("image-group");

            var picture1 = new FileImageWidget.from_file_transfer(file_transfers[0], 200);
            box.append(picture1);

            Box box1 = new Box(Orientation.VERTICAL, 4);

            var picture2 = new FileImageWidget.from_file_transfer(file_transfers[1], 100);
            box1.append(picture2);
            var picture3 = new FileImageWidget.from_file_transfer(file_transfers[2], 100);
            box1.append(picture3);
            box.append(box1);

            return box;
        } else {
            Box box = new Box(Orientation.VERTICAL, 4) {
                overflow = Overflow.HIDDEN,
                halign = Align.START
            };
            box.add_css_class("image-group");

            Box row_upper_row = new Box(Orientation.HORIZONTAL, 4);

            var picture1 = new FileImageWidget.from_file_transfer(file_transfers[0], 150);
            row_upper_row.append(picture1);

            var picture2 = new FileImageWidget.from_file_transfer(file_transfers[1], 150);
            row_upper_row.append(picture2);
            box.append(row_upper_row);

            if (file_transfers.size >= 4) {

                int size = 150;
                if (file_transfers.size == 5) size = 99;

                Box row_lower_row = new Box(Orientation.HORIZONTAL, 4);

                var picture3 = new FileImageWidget.from_file_transfer(file_transfers[2], size);
                row_lower_row.append(picture3);

                var picture4 = new FileImageWidget.from_file_transfer(file_transfers[3], size);
                row_lower_row.append(picture4);

                if (file_transfers.size == 5) {
                    var picture5 = new FileImageWidget.from_file_transfer(file_transfers[4], size);
                    row_lower_row.append(picture5);
                }

                box.append(row_lower_row);
            }

            return box;
        }
    }

    public static bool is_file_image(FileTransfer file_transfer) {
        return Dino.Util.is_glycin_supported_content_type(file_transfer.content_type);
    }
}