using GLib;

namespace Dino.Crypto {

public class EncrypterOutputStream : FilterOutputStream {
    private SymmetricCipherEncryption cipher;
    private size_t attached_taglen;
    private bool any_input = false;
    private bool tag_written = false;

    public EncrypterOutputStream(OutputStream base_stream, owned SymmetricCipherEncryption cipher, size_t attached_taglen = 0) {
        Object(base_stream: base_stream, close_base_stream: true);
        this.cipher = (owned) cipher;
        this.attached_taglen = attached_taglen;
    }

    public override ssize_t write(uint8[] buffer, Cancellable? cancellable = null) throws IOError {
        if (buffer.length == 0) return 0;
        uint8[] encrypted = encrypt(buffer);
        size_t written;
        base_stream.write_all(encrypted, out written, cancellable);
        return buffer.length;
    }

    public override async ssize_t write_async(uint8[]? buffer, int io_priority = GLib.Priority.DEFAULT, Cancellable? cancellable = null) throws IOError {
        if (buffer.length == 0) return 0;
        uint8[] encrypted = encrypt(buffer);
        yield write_all_to_base_async(encrypted, io_priority, cancellable);
        return buffer.length;
    }

    public override bool close(Cancellable? cancellable = null) throws IOError {
        uint8[]? tag = get_tag_to_write();
        if (tag != null) {
            size_t written;
            base_stream.write_all(tag, out written, cancellable);
        }
        if (close_base_stream) {
            return base_stream.close(cancellable);
        }
        return true;
    }

    public override async bool close_async(int io_priority = GLib.Priority.DEFAULT, Cancellable? cancellable = null) throws IOError {
        uint8[]? tag = get_tag_to_write();
        if (tag != null) {
            yield write_all_to_base_async(tag, io_priority, cancellable);
        }
        if (close_base_stream) {
            return yield base_stream.close_async(io_priority, cancellable);
        }
        return true;
    }

    private uint8[] encrypt(uint8[] buffer) throws IOError {
        if (tag_written) {
            throw new IOError.CLOSED("can't write after the authentication tag has been written");
        }
        any_input = true;
        uint8[] encrypted = new uint8[buffer.length];
        try {
            cipher.encrypt(encrypted, buffer);
        } catch (Error e) {
            throw new IOError.FAILED(@"$(e.domain) error while encrypting: $(e.message)");
        }
        return encrypted;
    }

    private uint8[]? get_tag_to_write() throws IOError {
        if (!any_input || tag_written || attached_taglen == 0) return null;
        tag_written = true;
        try {
            return cipher.get_tag(attached_taglen);
        } catch (Error e) {
            throw new IOError.FAILED(@"$(e.domain) error while getting tag: $(e.message)");
        }
    }

    private async void write_all_to_base_async(uint8[] buffer, int io_priority, Cancellable? cancellable) throws IOError {
        try {
            size_t written;
            yield base_stream.write_all_async(buffer, io_priority, cancellable, out written);
        } catch (IOError e) {
            throw e;
        } catch (Error e) {
            throw new IOError.FAILED("%s", e.message);
        }
    }
}

public class EncryptingInputStream : FilterInputStream {
    private SymmetricCipherEncryption cipher;
    private size_t attached_taglen;
    private uint8[]? tag = null;
    private int tag_pos = 0;
    private bool base_finished = false;

    public EncryptingInputStream(InputStream base_stream, owned SymmetricCipherEncryption cipher, size_t attached_taglen = 0) {
        Object(base_stream: base_stream, close_base_stream: true);
        this.cipher = (owned) cipher;
        this.attached_taglen = attached_taglen;
    }

    public override ssize_t read(uint8[] buffer, Cancellable? cancellable = null) throws IOError {
        if (buffer.length == 0) return 0;
        if (!base_finished) {
            ssize_t read = base_stream.read(buffer, cancellable);
            if (read > 0) {
                encrypt_in_place(buffer[0:read]);
                return read;
            }
            on_base_finished();
        }
        return read_tag(buffer);
    }

    public override async ssize_t read_async(uint8[]? buffer, int io_priority = GLib.Priority.DEFAULT, Cancellable? cancellable = null) throws IOError {
        if (buffer.length == 0) return 0;
        if (!base_finished) {
            ssize_t read = yield base_stream.read_async(buffer, io_priority, cancellable);
            if (read > 0) {
                encrypt_in_place(buffer[0:read]);
                return read;
            }
            on_base_finished();
        }
        return read_tag(buffer);
    }

    public override bool close(Cancellable? cancellable = null) throws IOError {
        if (close_base_stream) {
            return base_stream.close(cancellable);
        }
        return true;
    }

    public override async bool close_async(int io_priority = GLib.Priority.DEFAULT, Cancellable? cancellable = null) throws IOError {
        if (close_base_stream) {
            return yield base_stream.close_async(io_priority, cancellable);
        }
        return true;
    }

    private void encrypt_in_place(uint8[] buffer) throws IOError {
        uint8[] encrypted = new uint8[buffer.length];
        try {
            cipher.encrypt(encrypted, buffer);
        } catch (Error e) {
            throw new IOError.FAILED(@"$(e.domain) error while encrypting: $(e.message)");
        }
        Memory.copy(buffer, encrypted, buffer.length);
    }

    private void on_base_finished() throws IOError {
        base_finished = true;
        if (attached_taglen == 0) return;
        try {
            tag = cipher.get_tag(attached_taglen);
        } catch (Error e) {
            throw new IOError.FAILED(@"$(e.domain) error while getting tag: $(e.message)");
        }
    }

    private ssize_t read_tag(uint8[] buffer) {
        if (tag == null) return 0;
        int n = int.min(buffer.length, tag.length - tag_pos);
        Memory.copy(buffer, (uint8*) tag + tag_pos, n);
        tag_pos += n;
        return n;
    }
}

public class DecrypterInputStream : FilterInputStream {
    private SymmetricCipherDecryption cipher;
    private size_t attached_taglen;
    private uint8[] tail;
    private int tail_len = 0;
    private uint8[] read_buf = new uint8[0];
    private bool finished = false;

    public DecrypterInputStream(InputStream base_stream, owned SymmetricCipherDecryption cipher, size_t attached_taglen = 0) {
        Object(base_stream: base_stream, close_base_stream: true);
        this.cipher = (owned) cipher;
        this.attached_taglen = attached_taglen;
        this.tail = new uint8[attached_taglen];
    }

    public override ssize_t read(uint8[] buffer, Cancellable? cancellable = null) throws IOError {
        while (true) {
            if (finished || buffer.length == 0) return 0;
            prepare_read_buf(buffer.length);
            ssize_t read = base_stream.read(read_buf[tail_len:tail_len + buffer.length], cancellable);
            ssize_t decrypted = process_read(read, buffer);
            if (decrypted >= 0) return decrypted;
        }
    }

    public override async ssize_t read_async(uint8[]? buffer, int io_priority = GLib.Priority.DEFAULT, Cancellable? cancellable = null) throws IOError {
        while (true) {
            if (finished || buffer.length == 0) return 0;
            prepare_read_buf(buffer.length);
            ssize_t read = yield base_stream.read_async(read_buf[tail_len:tail_len + buffer.length], io_priority, cancellable);
            ssize_t decrypted = process_read(read, buffer);
            if (decrypted >= 0) return decrypted;
        }
    }

    public override bool close(Cancellable? cancellable = null) throws IOError {
        if (close_base_stream) {
            return base_stream.close(cancellable);
        }
        return true;
    }

    public override async bool close_async(int io_priority = GLib.Priority.DEFAULT, Cancellable? cancellable = null) throws IOError {
        if (close_base_stream) {
            return yield base_stream.close_async(io_priority, cancellable);
        }
        return true;
    }

    private void prepare_read_buf(int count) {
        if (read_buf.length < tail_len + count) {
            read_buf = new uint8[tail_len + count];
        }
        Memory.copy(read_buf, tail, tail_len);
    }

    private ssize_t process_read(ssize_t read, uint8[] buffer) throws IOError {
        if (read == 0) {
            finished = true;
            if (tail_len < attached_taglen) {
                throw new IOError.PARTIAL_INPUT("stream ended before the authentication tag was read");
            }
            if (attached_taglen > 0) {
                try {
                    cipher.check_tag(tail);
                } catch (Error e) {
                    throw new IOError.FAILED(@"$(e.domain) error while checking tag: $(e.message)");
                }
            }
            return 0;
        }
        int total = tail_len + (int) read;
        if (total <= attached_taglen) {
            Memory.copy(tail, read_buf, total);
            tail_len = total;
            return -1;
        }
        int data_len = total - (int) attached_taglen;
        try {
            cipher.decrypt(buffer[0:data_len], read_buf[0:data_len]);
        } catch (Error e) {
            throw new IOError.FAILED(@"$(e.domain) error while decrypting: $(e.message)");
        }
        Memory.copy(tail, (uint8*) read_buf + data_len, attached_taglen);
        tail_len = (int) attached_taglen;
        return data_len;
    }
}

}
