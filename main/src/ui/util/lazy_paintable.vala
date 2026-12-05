using Gdk;

class Dino.Ui.LazyPaintable : Paintable, Object {
    private const int64 TRANSITION_DURATION = 500000;
    private const int64 NO_INITIAL_TRANSITION_CUTOFF = 20000;

    private Paintable? previous = null;
    private Paintable? current = new ColorPaintable(RGBA() { red=0.5f, green=0.5f, blue=0.5f, alpha=0.3f });
    private PaintableLoader? loader;

    private double intrinsic_aspect_ratio;
    private int intrinsic_height;
    private int intrinsic_width;

    private bool current_invalidate_contents_connected = false;
    private bool loading = false;
    private int64 rendered_first = 0;
    private uint animation_timeout = 0;
    private uint shimmer_start_timeout = 0;
    private int64 transition_start = 0;
    private int64 loading_shimmer_start = 0;
    private bool shimmer_on_previous = false;

    public LazyPaintable set_initial(Paintable initial) {
        this.current = initial;
        invalidate_contents();
        return this;
    }

    public LazyPaintable set_initial_color(RGBA color) {
        this.current = new ColorPaintable(color);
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

    private static void on_shimmer_start_timeout(LazyPaintable self) {
        self.shimmer_start_timeout = 0;
        if (self.loading) self.invalidate_contents();
    }

    private float get_transition_progress() {
        float t = float.min((get_monotonic_time() - transition_start) / (float) TRANSITION_DURATION, 1f);
        return (float) Adw.Easing.EASE_IN_OUT_CUBIC.ease(t);
    }

    private bool should_shimmer_now() {
        return loading && get_monotonic_time() >= loading_shimmer_start;
    }

    private void push_shimmer(Gtk.Snapshot snapshot, double width, double height) {
        snapshot.push_mask(Gsk.MaskMode.ALPHA);
        float progress = (get_monotonic_time() % 2000000) / 1000000f - 0.5f;
        float size = float.max((float) width, (float) height);
        float start = (progress - 0.2f) * size;
        float end = (progress + 0.2f) * size;
        snapshot.append_linear_gradient(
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
        snapshot.pop();
    }

    public void snapshot(Gdk.Snapshot snapshot, double width, double height) {
        start_load();
        if (rendered_first == 0) rendered_first = get_monotonic_time();
        if (current != null) {
            bool shimmer_whole = should_shimmer_now();
            if (shimmer_whole && snapshot is Gtk.Snapshot) {
                push_shimmer((Gtk.Snapshot)snapshot, width, height);
            } else if (loading && shimmer_start_timeout == 0) {
                uint delay = (uint) ((loading_shimmer_start - get_monotonic_time()) / 1000 + 1);
                shimmer_start_timeout = WeakTimeout.add_once(delay, this, on_shimmer_start_timeout);
            }
            if (previous != null) {
                float transition_progress = get_transition_progress();
                if (transition_progress < 1f && snapshot is Gtk.Snapshot) {
                    ((Gtk.Snapshot)snapshot).push_cross_fade(transition_progress);
                    if (!shimmer_whole && shimmer_on_previous) push_shimmer((Gtk.Snapshot)snapshot, width, height);
                    previous.snapshot(snapshot, width, height);
                    if (!shimmer_whole && shimmer_on_previous) ((Gtk.Snapshot)snapshot).pop();
                    ((Gtk.Snapshot)snapshot).pop();
                    if (animation_timeout == 0) {
                        animation_timeout = WeakTimeout.add_once(10, this, on_timeout);
                    }
                } else {
                    previous = null;
                }
            }
            current.snapshot(snapshot, width, height);
            if (previous != null && snapshot is Gtk.Snapshot) {
                ((Gtk.Snapshot)snapshot).pop();
            }
            if (shimmer_whole && snapshot is Gtk.Snapshot) {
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
                int64 now = get_monotonic_time();
                loading_shimmer_start = now - now % 2000000 + 2000000;
                loader = this.loader;
            }
            if (loader != null) {
                loader.load.begin((_, res) => {
                    if (current_invalidate_contents_connected) {
                        current.invalidate_contents.disconnect(invalidate_contents);
                        current_invalidate_contents_connected = false;
                    }
                    try {
                        Paintable loaded = loader.load.end(res);
                        int64 now = get_monotonic_time();
                        if (rendered_first != 0 && (now - rendered_first) > NO_INITIAL_TRANSITION_CUTOFF) {
                            if (previous != null && get_transition_progress() < 1f) {
                                previous = new CrossFadePaintable(previous, current, get_transition_progress());
                            } else {
                                previous = current;
                            }
                            transition_start = now;
                            shimmer_on_previous = should_shimmer_now();
                        }
                        current = loaded;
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

    private class CrossFadePaintable : Paintable, Object {
        private Paintable start;
        private Paintable end;
        private float progress;

        public CrossFadePaintable(Paintable start, Paintable end, float progress) {
            this.start = start;
            this.end = end;
            this.progress = progress;
        }

        public override Gdk.PaintableFlags get_flags() {
            return Gdk.PaintableFlags.STATIC_CONTENTS;
        }

        public void snapshot(Gdk.Snapshot snapshot, double width, double height) {
            if (snapshot is Gtk.Snapshot) {
                ((Gtk.Snapshot)snapshot).push_cross_fade(progress);
                start.snapshot(snapshot, width, height);
                ((Gtk.Snapshot)snapshot).pop();
                end.snapshot(snapshot, width, height);
                ((Gtk.Snapshot)snapshot).pop();
            } else {
                end.snapshot(snapshot, width, height);
            }
        }
    }

    private class ColorPaintable : Paintable, Object {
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

    private class FileTextureLoader : PaintableLoader, Object {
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
