// zx_camera: a frame processor of zxc_processor.h in WebAssembly, in a worker
// of its own: the web's thread of a native processor. The page sends the
// compiled module, then frames (VideoFrame clones, or bytes), messages and the
// end; the worker copies each frame once, straight into the module's memory,
// and answers with what the processor emitted and reported.
//
// The structures of zxc_processor.h in wasm32, where a pointer is 4 bytes:
//   zxc_frame     128 bytes: struct_size 0, format 4, width 8, height 12,
//                 crop_x 16, crop_y 20, rotation 24, mirrored 28,
//                 color_matrix 32, full_range 36, time_ns 40, sequence 48,
//                 native_buffer 56, plane_count 60, reserved 64, planes 68;
//   zxc_plane      20 bytes: data 0, width 4, height 8, row_stride 12,
//                 pixel_stride 16;
//   zxc_context    16 bytes: struct_size 0, reserved 4, emit 8, fail 12;
//   zxc_processor  abi_version 0, struct_size 4, destroy 8, process 12,
//                 message 16.
'use strict';

const ABI_VERSION = 1;
const FRAME_SIZE = 128;
const CONTEXT_SIZE = 16;
const FORMATS = {
  NV12: 3, I420: 5, I420A: 5, RGBA: 6, RGBX: 6, BGRA: 7, BGRX: 7,
};
const NV12 = 3, I420 = 5, RGBA = 6;

// A module of two functions that call the worker: emit and fail, for the
// table of the processor's module, which calls them by their index there.
//   (func (export "emit") (param i32 i32 i32) ... call $js.emit)
//   (func (export "fail") (param i32 i32) ... call $js.fail)
const TRAMPOLINE = new Uint8Array([
  0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
  0x01, 0x0c, 0x02, 0x60, 0x03, 0x7f, 0x7f, 0x7f, 0x00, 0x60, 0x02, 0x7f,
  0x7f, 0x00,
  0x02, 0x15, 0x02, 0x02, 0x6a, 0x73, 0x04, 0x65, 0x6d, 0x69, 0x74, 0x00,
  0x00, 0x02, 0x6a, 0x73, 0x04, 0x66, 0x61, 0x69, 0x6c, 0x00, 0x01,
  0x03, 0x03, 0x02, 0x00, 0x01,
  0x07, 0x0f, 0x02, 0x04, 0x65, 0x6d, 0x69, 0x74, 0x00, 0x02, 0x04, 0x66,
  0x61, 0x69, 0x6c, 0x00, 0x03,
  0x0a, 0x15, 0x02, 0x0a, 0x00, 0x20, 0x00, 0x20, 0x01, 0x20, 0x02, 0x10,
  0x00, 0x0b, 0x08, 0x00, 0x20, 0x00, 0x20, 0x01, 0x10, 0x01, 0x0b,
]);

/** Thrown for a module that cannot run: the task does not start. */
class Refused extends Error {}

/** Thrown by an import the worker does not give, when it is called. */
class Missing extends Error {}

let processor = null;

// The page's time origin: the clock of ZxCamera.now, which a worker's
// performance.now() is not.
let origin = performance.timeOrigin;

/** Nanoseconds on the clock of ZxCamera.now. */
function monotonicNs() {
  return Math.round((performance.timeOrigin + performance.now() - origin) *
                    1e6);
}

class Processor {
  constructor(instance, create) {
    const exports = instance.exports;
    this.memory = exports.memory;
    this.malloc = exports.malloc;
    this.free = exports.free;
    this.table = exports.__indirect_function_table ??
        Object.values(exports).find((e) => e instanceof WebAssembly.Table);
    if (!(this.memory instanceof WebAssembly.Memory)) {
      throw new Refused('the module exports no memory');
    }
    for (const [name, value] of [['malloc', this.malloc], ['free', this.free],
                                 [create, exports[create]]]) {
      if (typeof value !== 'function') {
        throw new Refused(`the module exports no function ${name}`);
      }
    }
    if (!this.table) {
      throw new Refused('the module exports no table of functions: ' +
          'link with --export-table (Emscripten: -sALLOW_TABLE_GROWTH)');
    }
    // A reactor of WASI or Emscripten initializes itself here.
    if (typeof exports._initialize === 'function') exports._initialize();

    this.results = [];
    this.fails = [];
    this.inProcess = false;
    const trampoline = new WebAssembly.Instance(
        new WebAssembly.Module(TRAMPOLINE), {
          js: {
            emit: (context, data, size) => this.emit(data, size),
            fail: (context, message) => this.fail(message),
          },
        });
    let first;
    try {
      first = this.table.grow(2);
    } catch (error) {
      throw new Refused('the table of functions of the module cannot grow: ' +
          'link with --growable-table (Emscripten: -sALLOW_TABLE_GROWTH)');
    }
    this.table.set(first, trampoline.exports.emit);
    this.table.set(first + 1, trampoline.exports.fail);

    this.context = this.alloc(CONTEXT_SIZE);
    this.frame = this.alloc(FRAME_SIZE);
    const context = this.view();
    context.setUint32(this.context, CONTEXT_SIZE, true);
    context.setUint32(this.context + 4, 0, true);
    context.setUint32(this.context + 8, first, true);
    context.setUint32(this.context + 12, first + 1, true);
    this.pixels = 0;
    this.pixelsSize = 0;

    this.self = exports[create]() >>> 0;
    if (this.self === 0) throw new Refused(`${create}() returned NULL`);
    const me = this.view();
    const version = me.getUint32(this.self, true);
    const size = me.getUint32(this.self + 4, true);
    this.destroyAt = me.getUint32(this.self + 8, true);
    if (version !== ABI_VERSION) {
      this.destroy();
      throw new Refused(`the processor is of ABI version ${version}, the ` +
          `camera supports ${ABI_VERSION}`);
    }
    this.processAt = size >= 16 ? me.getUint32(this.self + 12, true) : 0;
    this.messageAt = size >= 20 ? me.getUint32(this.self + 16, true) : 0;
    if (this.destroyAt === 0 || this.processAt === 0) {
      this.destroy();
      throw new Refused('the processor lacks destroy or process');
    }
  }

  view() {
    return new DataView(this.memory.buffer);
  }

  alloc(size) {
    const address = this.malloc(size) >>> 0;
    if (address === 0) throw new Refused('no memory in the module');
    return address;
  }

  emit(data, size) {
    // As natively: nothing outside process().
    if (!this.inProcess) return;
    this.results.push(
        new Uint8Array(this.memory.buffer, data >>> 0, size >>> 0).slice()
            .buffer);
  }

  fail(message) {
    const bytes = new Uint8Array(this.memory.buffer);
    let end = message >>> 0;
    while (end < bytes.length && bytes[end] !== 0) end++;
    this.fails.push(new TextDecoder().decode(bytes.subarray(message >>> 0,
                                                            end)));
  }

  /** Room for [size] bytes of pixels, kept from frame to frame. */
  room(size) {
    if (this.pixelsSize < size) {
      if (this.pixels !== 0) this.free(this.pixels);
      this.pixels = 0;
      this.pixelsSize = 0;
      this.pixels = this.alloc(size);
      this.pixelsSize = size;
    }
    return this.pixels;
  }

  /** The planes of a frame copied to [at], as copyTo laid them out. */
  static planes(format, layout, at, width, height) {
    const half = (n) => (n + 1) >> 1;
    const plane = (i, step, shift, whole) => ({
      data: at + layout[i].offset + shift,
      width: whole ? width : half(width),
      height: whole ? height : half(height),
      rowStride: layout[i].stride,
      pixelStride: step,
    });
    switch (format) {
      case NV12:
        return [plane(0, 1, 0, true), plane(1, 2, 0), plane(1, 2, 1)];
      case I420:
        return [plane(0, 1, 0, true), plane(1, 1, 0), plane(2, 1, 0)];
      default:
        return [plane(0, 4, 0, true)];
    }
  }

  /** Copies a VideoFrame into the module's memory, then closes it; null for
   * a frame copied in another format than asked (Safari keeps its own). */
  async copyVideo(video) {
    try {
      let format = FORMATS[video.format];
      let options = {};
      if (format === undefined) {
        format = RGBA;
        options = {format: 'RGBA'};
      }
      const size = video.allocationSize(options);
      const at = this.room(size);
      // No call into the module until the copy is done: memory that grew
      // would leave the copy without its buffer.
      const layout = await video.copyTo(
          new Uint8Array(this.memory.buffer, at, size), options);
      if (options.format !== undefined && layout.length !== 1) {
        return null;
      }
      const rect = video.visibleRect;
      const width = rect ? rect.width : video.displayWidth;
      const height = rect ? rect.height : video.displayHeight;
      return {format, planes: Processor.planes(format, layout, at, width,
                                               height)};
    } finally {
      video.close();
    }
  }

  /** Copies the bytes of a frame the page copied, whose planes begin at
   * their offsets in them. */
  copyBytes(bytes, format, planes) {
    const at = this.room(bytes.byteLength);
    new Uint8Array(this.memory.buffer, at, bytes.byteLength)
        .set(new Uint8Array(bytes));
    return {
      format,
      planes: planes.map((p) => ({...p, data: at + p.offset})),
    };
  }

  writeFrame(meta, pixels) {
    const v = this.view();
    const f = this.frame;
    new Uint8Array(this.memory.buffer, f, FRAME_SIZE).fill(0);
    v.setUint32(f, FRAME_SIZE, true);
    v.setInt32(f + 4, pixels.format, true);
    v.setInt32(f + 8, meta.width, true);
    v.setInt32(f + 12, meta.height, true);
    v.setInt32(f + 24, meta.rotation, true);
    v.setInt32(f + 28, meta.mirrored ? 1 : 0, true);
    v.setInt32(f + 32, meta.colorMatrix, true);
    v.setInt32(f + 36, meta.fullRange ? 1 : 0, true);
    v.setBigInt64(f + 40, BigInt(meta.timeNs), true);
    v.setBigUint64(f + 48, BigInt(meta.sequence), true);
    v.setInt32(f + 60, pixels.planes.length, true);
    pixels.planes.forEach((p, i) => {
      const at = f + 68 + i * 20;
      v.setUint32(at, p.data, true);
      v.setInt32(at + 4, p.width, true);
      v.setInt32(at + 8, p.height, true);
      v.setInt32(at + 12, p.rowStride, true);
      v.setInt32(at + 16, p.pixelStride, true);
    });
  }

  async process(request) {
    const pixels = request.video ?
        await this.copyVideo(request.video) :
        this.copyBytes(request.bytes, request.format, request.planes);
    if (pixels === null) {
      return 0;
    }
    this.writeFrame(request.meta, pixels);
    const began = performance.now();
    this.inProcess = true;
    try {
      this.table.get(this.processAt)(this.self, this.frame, this.context);
    } finally {
      this.inProcess = false;
    }
    return Math.round((performance.now() - began) * 1000);
  }

  message(bytes) {
    const size = bytes.byteLength;
    const at = this.alloc(Math.max(size, 1));
    try {
      new Uint8Array(this.memory.buffer, at, size).set(new Uint8Array(bytes));
      this.table.get(this.messageAt)(this.self, at, size, this.context);
    } finally {
      this.free(at);
    }
  }

  destroy() {
    this.table.get(this.destroyAt)(this.self);
  }

  /** What the processor emitted and reported since the last call. */
  take() {
    const taken = {results: this.results, fails: this.fails};
    this.results = [];
    this.fails = [];
    return taken;
  }
}

/** The imports of [module]: a little of WASI and of Emscripten's runtime. */
function imports(module, memory) {
  const out = {};
  const view = () => new DataView(memory().buffer);
  const lines = {1: '', 2: ''};
  const wasi = {
    fd_write(fd, iovs, count, written) {
      const v = view();
      let text = '';
      let total = 0;
      for (let i = 0; i < count; i++) {
        const at = v.getUint32(iovs + i * 8, true);
        const length = v.getUint32(iovs + i * 8 + 4, true);
        text += new TextDecoder().decode(
            new Uint8Array(memory().buffer, at, length));
        total += length;
      }
      if (fd === 1 || fd === 2) {
        const all = lines[fd] + text;
        const parts = all.split('\n');
        lines[fd] = parts.pop();
        for (const line of parts) {
          (fd === 1 ? console.log : console.error)(line);
        }
      }
      v.setUint32(written, total, true);
      return 0;
    },
    clock_time_get(id, precision, time) {
      // 0: the time of day; the others: the clock of the frames' time_ns.
      view().setBigUint64(time, id === 0 ?
          BigInt(Date.now()) * 1000000n : BigInt(monotonicNs()), true);
      return 0;
    },
    clock_res_get(id, resolution) {
      view().setBigUint64(resolution, 1000n, true);
      return 0;
    },
    random_get(at, length) {
      for (let i = 0; i < length; i += 65536) {
        crypto.getRandomValues(new Uint8Array(memory().buffer, at + i,
                                              Math.min(65536, length - i)));
      }
      return 0;
    },
    environ_sizes_get(count, size) {
      view().setUint32(count, 0, true);
      view().setUint32(size, 0, true);
      return 0;
    },
    environ_get() { return 0; },
    args_sizes_get(count, size) {
      view().setUint32(count, 0, true);
      view().setUint32(size, 0, true);
      return 0;
    },
    args_get() { return 0; },
    fd_close() { return 0; },
    // EBADF: there are no files.
    fd_seek() { return 8; },
    fd_fdstat_get() { return 8; },
    proc_exit(code) { throw new Missing(`the processor exited with ${code}`); },
  };
  const env = {emscripten_notify_memory_growth() {}};
  for (const {module: from, name, kind} of WebAssembly.Module.imports(module)) {
    if (kind !== 'function') {
      throw new Refused(`the module imports the ${kind} ${from}.${name}: ` +
          'it should export its memory and table instead');
    }
    const given = (from === 'wasi_snapshot_preview1' ? wasi :
                   from === 'env' ? env : {})[name];
    (out[from] ??= {})[name] = given ?? (() => {
      throw new Missing(`the processor called ${from}.${name}, which ` +
          'zx_camera does not give on the web');
    });
  }
  return out;
}

let queue = Promise.resolve();

self.onmessage = (event) => {
  // One at a time, in order: a message waits for the frame before it.
  queue = queue.then(() => handle(event.data));
};

async function handle(request) {
  switch (request.type) {
    case 'start': {
      origin = request.origin;
      try {
        let memory = null;
        const instance = await WebAssembly.instantiate(
            request.module, imports(request.module, () => memory));
        memory = instance.exports.memory;
        processor = new Processor(instance, request.create);
        postMessage({type: 'started', messages: processor.messageAt !== 0});
      } catch (error) {
        processor = null;
        postMessage({type: 'refused', message: String(error.message ?? error)});
      }
      return;
    }
    case 'frame': {
      if (processor === null) {
        request.video?.close();
        return;
      }
      try {
        const micros = await processor.process(request);
        const {results, fails} = processor.take();
        postMessage({type: 'done', results, fails, micros}, results);
      } catch (error) {
        request.video?.close();
        const {results, fails} = processor.take();
        postMessage({
          type: 'done',
          results,
          fails,
          micros: 0,
          // A trap leaves the module as it was in the middle of something.
          error: `${error instanceof Missing ? '' : 'the processor trapped: '}` +
              `${error.message ?? error}`,
        }, results);
        processor = null;
      }
      return;
    }
    case 'message': {
      if (processor === null) return;
      try {
        processor.message(request.bytes);
        postMessage({type: 'messaged', fails: processor.take().fails});
      } catch (error) {
        postMessage({
          type: 'messaged',
          fails: processor.take().fails,
          error: `the processor trapped: ${error.message ?? error}`,
        });
        processor = null;
      }
      return;
    }
    case 'stop': {
      try {
        processor?.destroy();
      } catch (_) {
        // Ended anyway.
      }
      processor = null;
      postMessage({type: 'stopped'});
      return;
    }
  }
}
