namespace Xmpp.Xep.DataForms.MediaElement {
    public const string NS_URI = "urn:xmpp:media-element";

    public static MediaUri[] get_media(DataForm.Field field) {
        var media_node = field.node.get_subnode("media", NS_URI);
        if (media_node == null) return new MediaUri[0];

        var sub_nodes = media_node.get_subnodes("uri", NS_URI);
        MediaUri[] result = new MediaUri[sub_nodes.size];
        for(int i = 0; i < sub_nodes.size; i++) {
            result[i] = new MediaUri() {
                width = media_node.get_attribute_int("width", -1),
                height = media_node.get_attribute_int("height", -1),
                type = sub_nodes[i].get_attribute("type"),
                uri = sub_nodes[i].get_string_content()
            };
        }
        return result;
    }

    [Compact]
    public class MediaUri {
        public int width;
        public int height;
        public string? type;
        public string? uri;
    }
}
