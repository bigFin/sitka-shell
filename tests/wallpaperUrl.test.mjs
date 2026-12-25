import test from 'node:test';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { wallpaperUrl } from '../utils/scripts/wallpaperUrl.mjs';

test('wallpaper filenames round trip without treating punctuation as URL syntax', () => {
    for (const path of ['/wall/雪 #3? 100%.jpg', '/wall/a%20b.png', '/wall/a+b&c.jpg']) {
        const url = new URL(wallpaperUrl(path));
        assert.equal(url.hash + url.search, '');
        assert.equal(fileURLToPath(url), path);
    }
});

test('wallpaper preview and shell keep existing URLs and empty sources intact', () => {
    for (const url of ['file:///wall/a%20b.jpg', 'qrc:/wall.png', 'image://preview/1', ''])
        assert.equal(wallpaperUrl(url), url);
    assert.equal(wallpaperUrl(null), '');
});
