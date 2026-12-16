// Decode only in the browser, using its installed image codec. No network.
globalThis.miauConvertHeic = async (bytes, maxPixels, maxSide) => {
  const url = URL.createObjectURL(new Blob([bytes], {type: 'image/heic'}));
  const image = new Image();
  let canvas;
  let timeout;
  try {
    await new Promise((resolve, reject) => {
      timeout = setTimeout(() => reject(new Error('Decode timeout')), 15000);
      image.onload = resolve;
      image.onerror = () => reject(new Error('HEIC unavailable'));
      image.src = url;
    });
    const w = image.naturalWidth, h = image.naturalHeight;
    if (!w || !h || w * h > maxPixels) throw new Error('Image too large');
    const scale = Math.min(1, maxSide / Math.max(w, h));
    canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(w * scale));
    canvas.height = Math.max(1, Math.round(h * scale));
    const ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('Canvas unavailable');
    ctx.fillStyle = '#fff';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(image, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise((resolve, reject) => {
      canvas.toBlob(b => b ? resolve(b) : reject(new Error('Encode failed')), 'image/jpeg', 0.92);
    });
    return new Uint8Array(await blob.arrayBuffer());
  } finally {
    clearTimeout(timeout);
    image.onload = image.onerror = null;
    image.removeAttribute('src');
    URL.revokeObjectURL(url);
    if (canvas) canvas.width = canvas.height = 0;
  }
};
