// PNG in and out for the CLI, on Node's zlib alone (no packages to install).
// Reads what the art pipeline writes: 8-bit, non-interlaced, in any color
// type (Aseprite exports indexed sprites as palette PNGs). Writes RGBA.
"use strict";

const zlib = require("zlib");

const SIGNATURE = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
const CHANNELS = { 0: 1, 2: 3, 3: 1, 4: 2, 6: 4 };

// → {width, height, data: Uint8ClampedArray of RGBA}
function decode(buffer) {
	if (!buffer.subarray(0, 8).equals(SIGNATURE)) throw new Error("Not a PNG");
	let header = null;
	let palette = null;
	let transparency = null;
	const compressed = [];
	for (let offset = 8; offset < buffer.length;) {
		const length = buffer.readUInt32BE(offset);
		const type = buffer.toString("latin1", offset + 4, offset + 8);
		const body = buffer.subarray(offset + 8, offset + 8 + length);
		if (type === "IHDR") {
			header = { width: body.readUInt32BE(0), height: body.readUInt32BE(4), depth: body[8], colorType: body[9], interlace: body[12] };
		} else if (type === "PLTE") palette = body;
		else if (type === "tRNS") transparency = body;
		else if (type === "IDAT") compressed.push(body);
		offset += 12 + length;
	}
	if (!header || header.depth !== 8 || header.interlace !== 0 || !(header.colorType in CHANNELS)) {
		throw new Error("Unsupported PNG (needs 8-bit, non-interlaced)");
	}
	const { width, height, colorType } = header;
	const channels = CHANNELS[colorType];
	const stride = width * channels;
	const raw = zlib.inflateSync(Buffer.concat(compressed));
	const pixels = Buffer.alloc(stride * height);
	for (let y = 0; y < height; y++) {
		const filter = raw[y * (stride + 1)];
		const line = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
		for (let x = 0; x < stride; x++) {
			const left = x >= channels ? pixels[y * stride + x - channels] : 0;
			const up = y > 0 ? pixels[(y - 1) * stride + x] : 0;
			const upLeft = x >= channels && y > 0 ? pixels[(y - 1) * stride + x - channels] : 0;
			let predicted = 0;
			if (filter === 1) predicted = left;
			else if (filter === 2) predicted = up;
			else if (filter === 3) predicted = (left + up) >> 1;
			else if (filter === 4) {
				const estimate = left + up - upLeft;
				const distanceLeft = Math.abs(estimate - left);
				const distanceUp = Math.abs(estimate - up);
				const distanceUpLeft = Math.abs(estimate - upLeft);
				predicted = distanceLeft <= distanceUp && distanceLeft <= distanceUpLeft ? left : distanceUp <= distanceUpLeft ? up : upLeft;
			}
			pixels[y * stride + x] = (line[x] + predicted) & 255;
		}
	}
	const data = new Uint8ClampedArray(width * height * 4);
	for (let index = 0; index < width * height; index++) {
		const from = index * channels;
		const to = index * 4;
		if (colorType === 6) data.set(pixels.subarray(from, from + 4), to);
		else if (colorType === 2) data.set([pixels[from], pixels[from + 1], pixels[from + 2], 255], to);
		else if (colorType === 0) data.set([pixels[from], pixels[from], pixels[from], 255], to);
		else if (colorType === 4) data.set([pixels[from], pixels[from], pixels[from], pixels[from + 1]], to);
		else {
			const entry = pixels[from];
			const alpha = transparency && entry < transparency.length ? transparency[entry] : 255;
			data.set([palette[entry * 3], palette[entry * 3 + 1], palette[entry * 3 + 2], alpha], to);
		}
	}
	return { width, height, data };
}

const CRC_TABLE = Array.from({ length: 256 }, (_, index) => {
	let value = index;
	for (let bit = 0; bit < 8; bit++) value = value & 1 ? 0xedb88320 ^ (value >>> 1) : value >>> 1;
	return value >>> 0;
});

function chunk(type, body) {
	const head = Buffer.alloc(8);
	head.writeUInt32BE(body.length, 0);
	head.write(type, 4, "latin1");
	let crc = 0xffffffff;
	for (const byte of Buffer.concat([head.subarray(4), body])) crc = CRC_TABLE[(crc ^ byte) & 255] ^ (crc >>> 8);
	const tail = Buffer.alloc(4);
	tail.writeUInt32BE((crc ^ 0xffffffff) >>> 0, 0);
	return Buffer.concat([head, body, tail]);
}

// {width, height, data: RGBA} → a PNG file's bytes
function encode({ width, height, data }) {
	const header = Buffer.alloc(13);
	header.writeUInt32BE(width, 0);
	header.writeUInt32BE(height, 4);
	header.set([8, 6, 0, 0, 0], 8);
	const raw = Buffer.alloc((width * 4 + 1) * height);
	for (let y = 0; y < height; y++) {
		raw.set(data.subarray(y * width * 4, (y + 1) * width * 4), y * (width * 4 + 1) + 1);
	}
	return Buffer.concat([SIGNATURE, chunk("IHDR", header), chunk("IDAT", zlib.deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]);
}

module.exports = { decode, encode };
