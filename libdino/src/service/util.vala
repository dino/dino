using Dino.Entities;

namespace Dino.Util {
    public static Message.Type get_message_type_for_conversation(Conversation conversation) {
        switch (conversation.type_) {
            case Conversation.Type.CHAT:
                return Entities.Message.Type.CHAT;
            case Conversation.Type.GROUPCHAT:
                return Entities.Message.Type.GROUPCHAT;
            case Conversation.Type.GROUPCHAT_PM:
                return Entities.Message.Type.GROUPCHAT_PM;
            default:
                assert_not_reached();
        }
    }

    public static string get_stanza_type_for_conversation(Conversation conversation) {
        if (conversation.type_ == Conversation.Type.GROUPCHAT) {
            return Xmpp.MessageStanza.TYPE_GROUPCHAT;
        } else {
            return Xmpp.MessageStanza.TYPE_CHAT;
        }
    }

    public static Conversation.Type get_conversation_type_for_message(Message message) {
        switch (message.type_) {
            case Entities.Message.Type.CHAT:
                return Conversation.Type.CHAT;
            case Entities.Message.Type.GROUPCHAT:
                return Conversation.Type.GROUPCHAT;
            case Entities.Message.Type.GROUPCHAT_PM:
                return Conversation.Type.GROUPCHAT_PM;
            default:
                assert_not_reached();
        }
    }

    public static bool is_glycin_supported_content_type(Xmpp.FileContentType? content_type) {
        if (content_type == null) return false;

        string mime_type = content_type.get_mime_type();

        foreach (string supported_mime_type in Gly.Loader.get_mime_types()) {
            if (supported_mime_type == mime_type) return true;
        }
        return false;
    }

    public static Bytes downscale_premultiplied_rgba(Gly.Frame frame, int dst_width, int dst_height) {
        int src_width = (int) frame.get_width();
        int src_height = (int) frame.get_height();
        int src_stride = (int) frame.get_stride();
        unowned uint8[] src = frame.get_buf_bytes().get_data();

        uint8[] dst = new uint8[dst_width * dst_height * 4];
        for (int ty = 0; ty < dst_height; ty++) {
            int y0 = ty * src_height / dst_height;
            int y1 = int.max(y0 + 1, (ty + 1) * src_height / dst_height);
            for (int tx = 0; tx < dst_width; tx++) {
                int x0 = tx * src_width / dst_width;
                int x1 = int.max(x0 + 1, (tx + 1) * src_width / dst_width);

                uint64 r = 0, g = 0, b = 0, a = 0;
                for (int y = y0; y < y1; y++) {
                    int i = y * src_stride + x0 * 4;
                    for (int x = x0; x < x1; x++, i += 4) {
                        r += src[i];
                        g += src[i + 1];
                        b += src[i + 2];
                        a += src[i + 3];
                    }
                }

                int o = (ty * dst_width + tx) * 4;
                uint64 n = (uint64) (y1 - y0) * (x1 - x0);
                if (a > 0) {
                    dst[o] = (uint8) uint64.min(255, (r * 255 + a / 2) / a);
                    dst[o + 1] = (uint8) uint64.min(255, (g * 255 + a / 2) / a);
                    dst[o + 2] = (uint8) uint64.min(255, (b * 255 + a / 2) / a);
                }
                dst[o + 3] = (uint8) ((a + n / 2) / n);
            }
        }
        return new Bytes.take((owned) dst);
    }

    public static Gee.List<string> get_local_ip_addresses() {
        Gee.List<string> result = new Gee.ArrayList<string>();
        foreach (string ip_address in Nice.interfaces_get_local_ips(false)) {
            result.add(ip_address);
        }
        return result;
    }
}
