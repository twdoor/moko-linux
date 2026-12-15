/* Moko Linux float16-canvas upload shim (renderer side).
 *
 * Chromium on Linux cannot copy a float16 2D canvas into a WebGPU texture
 * ("Failed to copy content from external image"). Copying through an 8-bit
 * scratch canvas is done on the GPU and works, so 8-bit destinations take
 * that path. rgba16float destinations keep the exact float16 conversion.
 */
(() => {
  if (globalThis.__mokoF16ShimInstalled) return;
  globalThis.__mokoF16ShimInstalled = true;

  const isF16Canvas = (s) => {
    if (!s || !s.getContext) return null;
    const isCanvas = (typeof HTMLCanvasElement !== 'undefined' && s instanceof HTMLCanvasElement) ||
      (typeof OffscreenCanvas !== 'undefined' && s instanceof OffscreenCanvas);
    if (!isCanvas) return null;
    try {
      const ctx = s.getContext('2d');
      if (!ctx || !ctx.getContextAttributes) return null;
      const attrs = ctx.getContextAttributes();
      return attrs && attrs.colorType === 'float16' ? {ctx, attrs} : null;
    } catch { return null; }
  };

  const sizeOf = (size) => {
    if (!size) return null;
    if (Array.isArray(size)) return {w: size[0], h: size[1], d: size[2] ?? 1};
    return {w: size.width, h: size.height, d: size.depthOrArrayLayers ?? 1};
  };

  // Reusable 8-bit canvases for the GPU-side conversion, one per size.
  const scratch = new Map();
  const scratchFor = (w, h) => {
    const key = w + 'x' + h;
    let entry = scratch.get(key);
    if (entry) return entry;
    const canvas = typeof document !== 'undefined'
      ? document.createElement('canvas')
      : new OffscreenCanvas(w, h);
    if (canvas.width !== w) canvas.width = w;
    if (canvas.height !== h) canvas.height = h;
    const ctx = canvas.getContext('2d', {alpha: true, colorSpace: 'srgb'});
    entry = {canvas, ctx};
    if (scratch.size > 8) {
      const first = scratch.keys().next().value;
      scratch.delete(first);
    }
    scratch.set(key, entry);
    return entry;
  };

  const install = () => {
    if (typeof GPUQueue === 'undefined' || !GPUQueue.prototype) return false;
    const proto = GPUQueue.prototype;
    const orig = proto.copyExternalImageToTexture;
    if (!orig) return false;
    if (orig.__mokoF16Shim) return true;

    const shim = function (copy, dest, size) {
      let info;
      try { info = isF16Canvas(copy && copy.source); } catch { info = null; }
      if (!info || !dest || !dest.texture) return orig.apply(this, arguments);
      const format = dest.texture.format;
      const is8 = format === 'rgba8unorm' || format === 'rgba8unorm-srgb' ||
        format === 'bgra8unorm' || format === 'bgra8unorm-srgb';
      const is16 = format === 'rgba16float';
      if (!is8 && !is16) return orig.apply(this, arguments);

      const dim = sizeOf(size);
      if (!dim || !dim.w || !dim.h || dim.d !== 1) return orig.apply(this, arguments);

      const srcColor = (info.attrs.colorSpace || 'srgb');
      const dstColor = (dest.colorSpace || 'srgb');
      if (srcColor !== dstColor) return orig.apply(this, arguments);
      if (dest.premultipliedAlpha === false) return orig.apply(this, arguments);

      const origin = copy.origin || {x: 0, y: 0};

      if (is8) {
        // GPU-side path: draw the float16 canvas into an 8-bit canvas, then let
        // Chromium perform its normal (working) 8-bit external-image copy.
        try {
          const {canvas, ctx} = scratchFor(dim.w, dim.h);
          ctx.clearRect(0, 0, dim.w, dim.h);
          ctx.drawImage(copy.source, origin.x, origin.y, dim.w, dim.h, 0, 0, dim.w, dim.h);
          return orig.call(this, {
            source: canvas,
            origin: {x: 0, y: 0},
            flipY: copy.flipY === true,
          }, dest, [dim.w, dim.h, 1]);
        } catch (e) {
          try { console.warn('[moko-f16-shim] 8-bit fast path failed:', e && e.message || e); } catch {}
          return orig.apply(this, arguments);
        }
      }

      // rgba16float: exact CPU conversion (float16 canvas copies are broken).
      try {
        const image = info.ctx.getImageData(origin.x, origin.y, dim.w, dim.h, {pixelFormat: 'rgba-float16'});
        const src = image.data;
        const premul = dest.premultipliedAlpha === true;
        const flipY = copy.flipY === true;
        let out = src;
        if (premul) {
          for (let i = 0; i < out.length; i += 4) {
            const a = out[i + 3];
            if (a !== 1) { out[i] *= a; out[i + 1] *= a; out[i + 2] *= a; }
          }
        }
        if (flipY) {
          const flipped = new Float16Array(out.length);
          const row = dim.w * 4;
          for (let y = 0; y < dim.h; y++) {
            flipped.set(out.subarray((dim.h - 1 - y) * row, (dim.h - y) * row), y * row);
          }
          out = flipped;
        }
        const dstOrigin = dest.origin || {x: 0, y: 0, z: 0};
        this.writeTexture(
          {texture: dest.texture, mipLevel: dest.mipLevel || 0, origin: dstOrigin, aspect: dest.aspect || 'all'},
          out,
          {bytesPerRow: dim.w * 8, rowsPerImage: dim.h},
          [dim.w, dim.h, 1]
        );
        return;
      } catch (e) {
        try { console.warn('[moko-f16-shim] fallback:', e && e.message || e); } catch {}
        return orig.apply(this, arguments);
      }
    };
    shim.__mokoF16Shim = true;
    proto.copyExternalImageToTexture = shim;
    return true;
  };

  if (!install()) {
    const timer = setInterval(() => { if (install()) clearInterval(timer); }, 5);
    setTimeout(() => clearInterval(timer), 20000);
  }
})();
