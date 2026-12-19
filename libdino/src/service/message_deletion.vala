using Gee;

using Xmpp;
using Xmpp.Xep;
using Dino.Entities;

namespace Dino {

    public class MessageDeletion : StreamInteractionModule, MessageListener {
        public static ModuleIdentity<MessageDeletion> IDENTITY = new ModuleIdentity<MessageDeletion>("message_deletion");
        public string id { get { return IDENTITY.id; } }

        public signal void item_deleted(ContentItem content_item);

        private StreamInteractor stream_interactor;

        public static void start(StreamInteractor stream_interactor) {
            MessageDeletion m = new MessageDeletion(stream_interactor);
            stream_interactor.add_module(m);
        }

        public MessageDeletion(StreamInteractor stream_interactor) {
            this.stream_interactor = stream_interactor;

            stream_interactor.get_module(MessageProcessor.IDENTITY).received_pipeline.connect(this);
        }

        public bool is_deletable(Conversation conversation, ContentItem content_item) {
            MessageItem? message_item = content_item as MessageItem;
            return message_item != null && message_item.message.body != "";
        }

        public bool can_delete_for_everyone(Conversation conversation, ContentItem content_item) {
            if (conversation.type_ == Conversation.Type.GROUPCHAT) {
                // Moderation case
                bool muc_supports_moderation = stream_interactor.get_module(EntityInfo.IDENTITY)
                        .has_feature_cached(conversation.account, conversation.counterpart, Xmpp.Xep.MessageModeration.NS_URI);
                bool we_are_moderator = stream_interactor.get_module(MucManager.IDENTITY).get_own_role(conversation) == Xmpp.Xep.Muc.Role.MODERATOR;
                bool can_moderate = muc_supports_moderation && we_are_moderator;

                // Deletion as sender case
                string? own_occupant_id = stream_interactor.get_module(MucManager.IDENTITY).get_own_occupant_id(conversation.account, conversation.counterpart);
                bool can_remove_own = own_occupant_id != null && is_occupant_id_sender(conversation, content_item, own_occupant_id);

                return can_moderate || can_remove_own;
            } else if (conversation.type_ == Conversation.Type.CHAT) {
                return content_item.jid.equals_bare(conversation.account.bare_jid);
            }
            return false;
        }

        public void delete_globally(Conversation conversation, ContentItem content_item) {
            var stream = stream_interactor.get_stream(conversation.account);
            if (stream == null) return;

            string message_id_to_delete = stream_interactor.get_module(ContentItemStore.IDENTITY).get_message_id_for_content_item(conversation, content_item);

            if (conversation.type_ == Conversation.Type.GROUPCHAT) {
                bool we_are_moderator = stream_interactor.get_module(MucManager.IDENTITY).get_own_role(conversation) == Xmpp.Xep.Muc.Role.MODERATOR;
                string? own_occupant_id = stream_interactor.get_module(MucManager.IDENTITY).get_own_occupant_id(conversation.account, conversation.counterpart);
                bool is_own_message = own_occupant_id != null && is_occupant_id_sender(conversation, content_item, own_occupant_id);

                if (!we_are_moderator && !is_own_message) {
                    return;
                } else if (we_are_moderator && !is_own_message) {
                    Xmpp.Xep.MessageModeration.moderate.begin(stream, conversation.counterpart, message_id_to_delete);
                    return;
                }
            }

            MessageStanza stanza = new MessageStanza() { to = conversation.counterpart, type_=Util.get_stanza_type_for_conversation(conversation) };
            Xmpp.Xep.MessageRetraction.set_retract_id(stanza, message_id_to_delete);
            MessageProcessingHints.set_message_hint(stanza, MessageProcessingHints.HINT_STORE);
            stream.get_module(MessageModule.IDENTITY).send_message.begin(stream, stanza);

            if (conversation.type_ == Conversation.Type.CHAT) {
                delete_locally(conversation, content_item);
            } // Message will be deleted locally when the MUC server the reflection / deletion
        }

        public void delete_locally(Conversation conversation, ContentItem content_item) {
            // If it's a file transfer, remove the file
            if (content_item.type_ == FileItem.TYPE) {
                FileItem file_item = (FileItem) content_item;
                if (file_item.file_transfer.path != null) {
                    file_item.file_transfer.get_file().delete_async.begin();
                }
            } else if (content_item.type_ == FileGroupItem.TYPE) {
                FileGroupItem file_group_item = (FileGroupItem) content_item;
                foreach (FileTransfer file_transfer in file_group_item.file_group.file_transfers) {
                    if (file_transfer.path != null) {
                        file_transfer.get_file().delete_async.begin();
                    }
                }
            }

            // Mark the (underlying) message as removed and clear the body
            Message? message = stream_interactor.get_module(ContentItemStore.IDENTITY).get_message_for_content_item(conversation, content_item);
            if (message != null) {
                message.body = "";
            }

            item_deleted(content_item);
        }

        public string[] after_actions_const = new string[]{ };
        public override string action_group { get { return "DELETE"; } }
        public override string[] after_actions { get { return after_actions_const; } }

        public override async bool run(Entities.Message message, Xmpp.MessageStanza stanza, Conversation conversation) {
            string? delete_message_id = Xep.MessageRetraction.get_retract_id(stanza);
            if (delete_message_id == null) return false;

            ContentItem? content_item = stream_interactor.get_module(ContentItemStore.IDENTITY).get_content_item_for_referencing_id(conversation, delete_message_id);
            if (content_item != null) {
                if (is_removal_allowed(conversation, content_item, stanza)) {
                    delete_locally(conversation, content_item);
                } else {
                    debug("Ignoring deletion request: %s wants to remove message %s content item id %i",
                            message.from.to_string(), delete_message_id, content_item.id);
                }
            }

            return true;
        }

        private bool is_occupant_id_sender(Conversation conversation, ContentItem content_item, string occupant_id) {
            bool muc_supports_occupant_ids = stream_interactor.get_module(EntityInfo.IDENTITY)
                    .has_feature_cached(conversation.account, conversation.counterpart, Xmpp.Xep.OccupantIds.NS_URI);
            if (!muc_supports_occupant_ids) return false;

            int occupant_db_id = stream_interactor.get_module(OccupantIdStore.IDENTITY).get_occupant_db_id(conversation.account, occupant_id, conversation.counterpart);
            Message? message = stream_interactor.get_module(ContentItemStore.IDENTITY).get_message_for_content_item(conversation, content_item);
            return message != null &&
                    occupant_db_id != -1 &&
                    message.occupant_db_id == occupant_db_id;
        }

        private bool is_removal_allowed(Conversation conversation, ContentItem content_item, MessageStanza removal_stanza) {
            Jid removed_by = removal_stanza.from;

            if (conversation.type_ == Conversation.Type.CHAT) {
                return removed_by.equals_bare(content_item.jid);
            } else if (conversation.type_ == Conversation.Type.GROUPCHAT) {
                // Handle moderation by moderator
                // MUC moderations should always come from the MUC bare JID.
                bool muc_supports_moderation = stream_interactor.get_module(EntityInfo.IDENTITY)
                        .has_feature_cached(conversation.account, conversation.counterpart, Xmpp.Xep.MessageModeration.NS_URI);
                bool moderated_by_moderator = muc_supports_moderation && removed_by.equals(conversation.counterpart);

                // Handle deletion by sender
                string? removal_occupant_id = OccupantIds.get_occupant_id(removal_stanza.stanza);
                bool removed_by_sender = removal_occupant_id != null && is_occupant_id_sender(conversation, content_item, removal_occupant_id);

                return moderated_by_moderator || removed_by_sender;
            }

            return false;
        }
    }

}
