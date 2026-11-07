using GLib;
using Gee;

using Xmpp;
using Xmpp.Xep;
using Dino.Entities;


namespace Dino {
    public interface FileMetadataProvider : Object {
        public abstract bool supports_file(File file);
        public abstract async void fill_metadata(File file, Xep.FileMetadataElement.FileMetadata metadata);
    }

    class GenericFileMetadataProvider: Dino.FileMetadataProvider, Object {
        public bool supports_file(File file) {
            return true;
        }

        public async void fill_metadata(File file, Xep.FileMetadataElement.FileMetadata metadata) {
            FileInfo info = file.query_info("*", FileQueryInfoFlags.NONE);

            metadata.name = info.get_display_name();
            metadata.content_type = new FileContentType.from_file_info(info);
            metadata.size = info.get_size();
            metadata.date = info.get_modification_date_time();

            var checksum_types = new ArrayList<ChecksumType>.wrap(new ChecksumType[] { ChecksumType.SHA256, ChecksumType.SHA512 });
            var file_hashes = yield compute_file_hashes(file, checksum_types);

            metadata.hashes.add(new CryptographicHashes.Hash.with_checksum(ChecksumType.SHA256, file_hashes[ChecksumType.SHA256]));
            metadata.hashes.add(new CryptographicHashes.Hash.with_checksum(ChecksumType.SHA512, file_hashes[ChecksumType.SHA512]));
        }
    }

    public class ImageFileMetadataProvider: Dino.FileMetadataProvider, Object {
        public bool supports_file(File file) {
            FileContentType content_type = new FileContentType.from_file(file);
            return Dino.Util.is_glycin_supported_content_type(content_type);
        }

        private const int[] THUMBNAIL_DIMS = { 1, 2, 3, 4, 8 };
        private const string MIME_TYPE = "image/png";

        public async void fill_metadata(File file, Xep.FileMetadataElement.FileMetadata metadata) {
            try {
                var loader = new Gly.Loader(file);
                loader.set_accepted_memory_formats(Gly.MemoryFormatSelection.R8G8B8A8_PREMULTIPLIED);
                var image = yield loader.load_async(null);
                var frame = yield image.next_frame_async(null);
                metadata.width = (int) frame.get_width();
                metadata.height = (int) frame.get_height();

                if (frame.get_memory_format() != Gly.MemoryFormat.R8G8B8A8_PREMULTIPLIED) {
                    warning("Unexpected memory format %s", frame.get_memory_format().to_string());
                    return;
                }

                float ratio = (float)metadata.width / (float) metadata.height;
                int thumbnail_width = -1;
                int thumbnail_height = -1;
                float diff = float.INFINITY;
                for (int i = 0; i < THUMBNAIL_DIMS.length; i++) {
                    int test_width = THUMBNAIL_DIMS[i];
                    int test_height = THUMBNAIL_DIMS[THUMBNAIL_DIMS.length - 1 - i];
                    float test_ratio = (float)test_width / (float)test_height;
                    float test_diff = (test_ratio - ratio).abs();
                    if (test_diff < diff) {
                        thumbnail_width = test_width;
                        thumbnail_height = test_height;
                        diff = test_diff;
                    }
                }

                Bytes pixels = yield run_in_thread<Bytes>(() => Dino.Util.downscale_premultiplied_rgba(frame, thumbnail_width, thumbnail_height));
                var creator = new Gly.Creator(MIME_TYPE);
                creator.add_frame(thumbnail_width, thumbnail_height, Gly.MemoryFormat.R8G8B8A8, pixels);
                Gly.EncodedImage encoded = yield creator.create_async(null);

                var thumbnail = new Xep.JingleContentThumbnails.Thumbnail();
                thumbnail.uri = "data:image/png;base64," + Base64.encode(encoded.get_data().get_data());
                thumbnail.media_type = MIME_TYPE;
                thumbnail.width = thumbnail_width;
                thumbnail.height = thumbnail_height;
                metadata.thumbnails.add(thumbnail);
            } catch (Error e) {
                warning("Failed generating metadata for %s: %s", file.get_basename(), e.message);
            }
        }
    }
}

