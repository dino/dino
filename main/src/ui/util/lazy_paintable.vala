using Gdk;

class Dino.Ui.LazyPaintable : Paintable, Object {
    private Paintable? current = new ColorPaintable(RGBA() { red=0.5f, green=0.5f, blue=0.5f, alpha=0.4f });
    private bool current_invalidate_contents_connected = false;
    private bool loading = false;
    private PaintableLoader? loader;
    private double intrinsic_aspect_ratio;
    private int intrinsic_height;
    private int intrinsic_width;
    private uint animation_timeout = 0;

    public LazyPaintable set_initial(Paintable initial) {
        this.current = initial;
        invalidate_contents();
        return this;
    }

    public LazyPaintable set_loader(PaintableLoader loader) {
        this.loader = loader;
        invalidate_contents();
        return this;
    }

    public LazyPaintable set_loader_for_texture_file(File file) {
        return set_loader(new FileTextureLoader(file));
    }

    public LazyPaintable set_intrinsic_size(int intrinsic_width, int intrinsic_height, double intrinsic_aspect_ratio = -1.0) {
        this.intrinsic_width = intrinsic_width;
        this.intrinsic_height = intrinsic_height;
        if (intrinsic_aspect_ratio == -1.0) intrinsic_aspect_ratio = (double) intrinsic_width / (double) intrinsic_height;
        this.intrinsic_aspect_ratio = intrinsic_aspect_ratio;
        return this;
    }

    public override Gdk.Paintable get_current_image() {
        if (current != null) return current;
        return Gdk.Paintable.empty(0, 0);
    }

    public override Gdk.PaintableFlags get_flags() {
        Gdk.PaintableFlags res = 0;
        if (intrinsic_height != 0 && intrinsic_width != 0) res |= Gdk.PaintableFlags.STATIC_SIZE;
        return res;
    }

    public override double get_intrinsic_aspect_ratio() {
        if (intrinsic_aspect_ratio > 0.0) return intrinsic_aspect_ratio;
        if (current != null) return current.get_intrinsic_aspect_ratio();
        return 0.0;
    }

    public override int get_intrinsic_height() {
        if (intrinsic_height > 0) return intrinsic_height;
        if (current != null) return current.get_intrinsic_height();
        return 0;
    }

    public override int get_intrinsic_width() {
        if (intrinsic_width > 0) return intrinsic_width;
        if (current != null) return current.get_intrinsic_width();
        return 0;
    }

    private static void on_timeout(LazyPaintable self) {
        self.animation_timeout = 0;
        self.invalidate_contents();
    }

    public void snapshot(Gdk.Snapshot snapshot, double width, double height) {
        start_load();
        if (current != null) {
            if (loading && snapshot is Gtk.Snapshot) {
                ((Gtk.Snapshot)snapshot).push_mask(Gsk.MaskMode.ALPHA);
                float progress = (get_monotonic_time() % 2000000) / 1000000f;
                float size = float.max((float) width, (float) height);
                float start = (progress - 0.2f) * size;
                float end = (progress + 0.2f) * size;
                ((Gtk.Snapshot)snapshot).append_linear_gradient(
                        Graphene.Rect().init(0, 0, (float) width, (float) height),
                        Graphene.Point().init(start, start),
                        Graphene.Point().init(end, end),
                        {
                            Gsk.ColorStop() { offset=0f, color=RGBA() { red=1f, green=1f, blue=1f, alpha=1f } },
                            Gsk.ColorStop() { offset=0.6f, color=RGBA() { red=1f, green=1f, blue=1f, alpha=0.8f } },
                            Gsk.ColorStop() { offset=1f, color=RGBA() { red=1f, green=1f, blue=1f, alpha=1f } }
                        }
                );
                if (animation_timeout == 0) {
                    animation_timeout = WeakTimeout.add_once(10, this, on_timeout);
                }
                ((Gtk.Snapshot)snapshot).pop();
            }
            current.snapshot(snapshot, width, height);
            if (loading && snapshot is Gtk.Snapshot) {
                ((Gtk.Snapshot)snapshot).pop();
            }
            if ((current.get_flags() & Gdk.PaintableFlags.STATIC_CONTENTS) == 0) {
                if (!current_invalidate_contents_connected) {
                    current.invalidate_contents.connect(invalidate_contents);
                    current_invalidate_contents_connected = true;
                }
            }
        }
    }

    private void start_load() {
        if (loader != null) {
            PaintableLoader? loader = null;
            if (!loading) {
                loading = true;
                loader = this.loader;
            }
            if (loader != null) {
                loader.load.begin((_, res) => {
                    if (current_invalidate_contents_connected) {
                        current.invalidate_contents.disconnect(invalidate_contents);
                        current_invalidate_contents_connected = false;
                    }
                    try {
                        current = loader.load.end(res);
                    } catch (Error e) {
                        warning("Failed loading from loader: %s", e.message);
                    }
                    loading = false;
                    if (this.loader == loader) this.loader = null;
                    if (intrinsic_height <= 0 || intrinsic_width <= 0) invalidate_size();
                    invalidate_contents();
                });
            }
        }
    }

    public class ColorPaintable : Paintable, Object {
        private RGBA color;

        public ColorPaintable(RGBA color) {
            this.color = color;
        }

        public override Gdk.PaintableFlags get_flags() {
            return Gdk.PaintableFlags.STATIC_CONTENTS;
        }

        public void snapshot(Gdk.Snapshot _snapshot, double width, double height) {
            var snapshot = _snapshot as Gtk.Snapshot;
            snapshot.append_color(color, Graphene.Rect().init(0, 0, (float) width, (float) height));
        }
    }

    public interface PaintableLoader : Object {
        public abstract async Paintable load() throws Error;
    }

    public class FileTextureLoader : PaintableLoader, Object {
        private File file;

        public FileTextureLoader(File file) {
            this.file = file;
        }

        public async Paintable load() throws Error {
            var loader = new Gly.Loader(file);
            var image = yield loader.load_async(null);
            var frame = yield image.next_frame_async(null);
            return GlyGtk4.frame_get_texture(frame);
        }
    }
}
