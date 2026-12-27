/* The New Year salute of somov.org, loaded by site.js on 1 January, once for each visitor, and by the
   button next to the snowflake. Without sound.
   The same salute as in Fluffo (native/src/fireworks.rs and fireworksdraw.rs there): the numbers are kept as they are.
   - rockets climb with a golden tail and burst; stars are born white-hot, burn in their colour, die as embers;
   - peony (sometimes double), golden willow, crossette (stars split in four), glitter; a finale in the last fifth;
   - drawn like a long exposure: the light of past frames stays and fades, with a soft glow around it;
   - the page is dimmed under it, "Happy New Year!" stands in the middle for the first six seconds
     (not when the button is pressed on another day).
   Clicks go through to the page; only the button at the top right (or Esc) ends the show. */
(function () {
  'use strict';
  if (window.somovFireworks) return;

  const greet = !!document.currentScript.dataset.greeting;
  const LENGTH = 60;          // s, rockets go up for this long
  const DIM = 0.72;           // how dark the page gets under the lights
  const GRAVITY = 260;
  const GOLD = [1, 0.72, 0.32];
  const PALETTE = [
    [1, 0.18, 0.28], [1, 0.78, 0.3], [0.3, 0.75, 1], [0.45, 1, 0.45],
    [0.8, 0.35, 1], [1, 0.5, 0.15], [0.35, 1, 0.95], [1, 0.4, 0.75],
  ];
  const SHELLS = ['peony', 'willow', 'crossette', 'glitter'];
  const MAX_STARS = 16000;    // 4 corners each, 16-bit indices
  const u = (a, b) => a + (b - a) * Math.random();
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));

  /* -- The picture: WebGL ---------------------------------------------------- */

  const canvas = document.createElement('canvas');
  const gl = canvas.getContext('webgl', { alpha: true, antialias: false, depth: false, premultipliedAlpha: true });
  if (!gl) return;            // no WebGL: no salute, the page is as always

  const program = (vertex, fragment) => {
    const p = gl.createProgram();
    [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, 'precision highp float;' + fragment]].forEach(([type, source]) => {
      const s = gl.createShader(type);
      gl.shaderSource(s, source);
      gl.compileShader(s);
      gl.attachShader(p, s);
    });
    gl.bindAttribLocation(p, 0, 'pos');
    gl.bindAttribLocation(p, 1, 'local');
    gl.bindAttribLocation(p, 2, 'shape');
    gl.bindAttribLocation(p, 3, 'color');
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) return null;
    const at = {};
    return { use: () => gl.useProgram(p), at: name => (name in at ? at[name] : (at[name] = gl.getUniformLocation(p, name))) };
  };
  // A star: a round-ended streak from where it was to where it is (shape = length, radius); length < 0: a burst's soft flash
  const starProgram = program(
    'attribute vec2 pos, local, shape; attribute vec4 color; uniform vec2 size; varying vec2 l, s; varying vec4 c;'
    + 'void main() { l = local; s = shape; c = color; gl_Position = vec4(pos.x / size.x * 2. - 1., 1. - pos.y / size.y * 2., 0., 1.); }',
    'varying vec2 l, s; varying vec4 c; void main() { float k;'
    + 'if (s.x < 0.) { float d = length(l) / s.y; k = d < .25 ? mix(1., .35, d / .25) : .35 * max(0., (1. - d) / .75); }'
    + 'else { float d = length(vec2(l.x - clamp(l.x, 0., s.x), l.y)); k = clamp(s.y + .5 - d, 0., 1.); }'
    + 'float a = c.a * k; gl_FragColor = vec4(c.rgb * a, a); }');
  const WHOLE = 'attribute vec2 pos; varying vec2 uv; void main() { uv = pos * .5 + .5; gl_Position = vec4(pos, 0., 1.); }';
  // The last frame's light, dimmed and with a little taken off, so faint streaks do reach zero
  const fadeProgram = program(WHOLE, 'varying vec2 uv; uniform sampler2D a; uniform float keep, less;'
    + 'void main() { gl_FragColor = max(texture2D(a, uv) * keep - less, 0.); }');
  // Gaussian blur along one direction; with dir = 0 a plain copy to a smaller picture
  const blurProgram = program(WHOLE, 'varying vec2 uv; uniform sampler2D a; uniform vec2 dir; void main() { vec4 c = vec4(0.); float w = 0.;'
    + 'for (int i = -4; i <= 4; i++) { float f = float(i), g = exp(-f * f / 8.); c += texture2D(a, uv + dir * f) * g; w += g; }'
    + 'gl_FragColor = c / w; }');
  // Dark veil, wide glow, near glow and the light itself, one over another (premultiplied)
  const showProgram = program(WHOLE, 'varying vec2 uv; uniform sampler2D a, near, wide; uniform float dim; void main() {'
    + 'vec4 o = vec4(0., 0., 0., dim), c = texture2D(wide, uv) * .5; o = c + o * (1. - c.a);'
    + 'c = texture2D(near, uv) * .5; o = c + o * (1. - c.a); c = texture2D(a, uv); gl_FragColor = c + o * (1. - c.a); }');
  if (!starProgram || !fadeProgram || !blurProgram || !showProgram) return;

  const FLOATS = 10;          // pos 2, local 2, shape 2, color 4
  const vertices = new Float32Array(MAX_STARS * 4 * FLOATS);
  const indices = new Uint16Array(MAX_STARS * 6);
  for (let i = 0; i < MAX_STARS; i++) indices.set([0, 1, 2, 2, 1, 3].map(k => i * 4 + k), i * 6);
  const starBuffer = gl.createBuffer(), indexBuffer = gl.createBuffer(), wholeBuffer = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, starBuffer);
  gl.bufferData(gl.ARRAY_BUFFER, vertices.byteLength, gl.DYNAMIC_DRAW);
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, indexBuffer);
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, indices, gl.STATIC_DRAW);
  gl.bindBuffer(gl.ARRAY_BUFFER, wholeBuffer);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0);
  gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);

  const target = (w, h) => {
    const t = { w: Math.max(1, Math.round(w)), h: Math.max(1, Math.round(h)), texture: gl.createTexture(), frame: gl.createFramebuffer() };
    gl.bindTexture(gl.TEXTURE_2D, t.texture);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, t.w, t.h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.bindFramebuffer(gl.FRAMEBUFFER, t.frame);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t.texture, 0);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT);
    return t;
  };

  let W = 0, H = 0, scale = 1;       // the show is counted in CSS px; scale: smaller bursts on small screens
  let px = 1, quality = 1;           // canvas pixels in a CSS px; quality goes down when the device cannot keep up
  let light = [], half = [], quarter = null, eighth = [];
  function resize() {
    W = window.innerWidth;
    H = window.innerHeight;
    scale = clamp(Math.min(W / 900, H / 800), 0.55, 1);
    px = Math.min(window.devicePixelRatio || 1, 2, Math.sqrt(3.7e6 / (W * H))) * quality;
    [...light, ...half, quarter, ...eighth].forEach(t => { if (t) { gl.deleteTexture(t.texture); gl.deleteFramebuffer(t.frame); } });
    const w = canvas.width = Math.round(W * px), h = canvas.height = Math.round(H * px);
    light = [target(w, h), target(w, h)];
    half = [target(w / 2, h / 2), target(w / 2, h / 2)];
    quarter = target(w / 4, h / 4);
    eighth = [target(w / 8, h / 8), target(w / 8, h / 8)];
  }

  const bindTexture = (unit, t) => { gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, t.texture); };
  const whole = to => {
    gl.bindFramebuffer(gl.FRAMEBUFFER, to ? to.frame : null);
    gl.viewport(0, 0, to ? to.w : canvas.width, to ? to.h : canvas.height);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
  };
  const blur = (from, to, dx, dy) => {
    bindTexture(0, from);
    gl.uniform2f(blurProgram.at('dir'), dx / from.w, dy / from.h);
    whole(to);
  };

  let count = 0;
  // One quad: from a to b (CSS px), r and the clear rim around it in canvas px
  function quad(ax, ay, bx, by, r, soft, c, alpha) {
    if (count >= MAX_STARS) return;
    ax *= px; ay *= px; bx *= px; by *= px;
    const len = Math.hypot(bx - ax, by - ay);
    const cos = len ? (bx - ax) / len : 1, sin = len ? (by - ay) / len : 0;
    const rim = r + 1;
    let o = count++ * 4 * FLOATS;
    for (let k = 0; k < 4; k++) {
      const x = k & 1 ? len + rim : -rim, y = k & 2 ? rim : -rim;
      vertices[o] = ax + x * cos - y * sin;
      vertices[o + 1] = ay + x * sin + y * cos;
      vertices[o + 2] = x;
      vertices[o + 3] = y;
      vertices[o + 4] = soft ? -1 : len;
      vertices[o + 5] = r;
      vertices[o + 6] = c[0];
      vertices[o + 7] = c[1];
      vertices[o + 8] = c[2];
      vertices[o + 9] = alpha;
      o += FLOATS;
    }
  }

  const WHITE = [1, 1, 1], tint = [0, 0, 0];
  function draw(dt) {
    const [old, now] = light;
    gl.disable(gl.BLEND);
    gl.bindBuffer(gl.ARRAY_BUFFER, wholeBuffer);
    gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
    fadeProgram.use();
    bindTexture(0, old);
    gl.uniform1f(fadeProgram.at('keep'), Math.pow(0.88, dt * 60));
    gl.uniform1f(fadeProgram.at('less'), 0.012);
    whole(now);

    count = 0;
    for (const f of flashes) {
      const k = Math.max(0, 1 - f.age / 0.35);
      quad(f.x, f.y, f.x, f.y, f.radius * 0.55 * (0.6 + 0.4 * f.age / 0.35) * px, true, WHITE, 0.1 * k * k);
    }
    for (const p of sparks) {
      const b = glow(p);
      if (b <= 0.01) continue;
      const moving = (Math.abs(p.x - p.px) + Math.abs(p.y - p.py)) * px >= 0.5;
      const r = Math.max(0.3, p.size * 1.45 * (moving ? 0.5 : 0.6) * px);
      quad(moving ? p.px : p.x, moving ? p.py : p.y, p.x, p.y, r, false, tint, Math.min(1, b * 1.5));
    }
    if (count) {
      gl.enable(gl.BLEND);
      starProgram.use();
      gl.uniform2f(starProgram.at('size'), now.w, now.h);
      gl.bindBuffer(gl.ARRAY_BUFFER, starBuffer);
      gl.bufferSubData(gl.ARRAY_BUFFER, 0, vertices.subarray(0, count * 4 * FLOATS));
      [2, 2, 2, 4].forEach((size, i) => {
        gl.enableVertexAttribArray(i);
        gl.vertexAttribPointer(i, size, gl.FLOAT, false, FLOATS * 4, i * 8);
      });
      gl.drawElements(gl.TRIANGLES, count * 6, gl.UNSIGNED_SHORT, 0);
      gl.disable(gl.BLEND);
      [1, 2, 3].forEach(i => gl.disableVertexAttribArray(i));
      gl.bindBuffer(gl.ARRAY_BUFFER, wholeBuffer);
      gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
    }

    // The glow: blurs of 4 and 16 px, made on small copies of the picture
    const step = scale * px;
    blurProgram.use();
    blur(now, half[0], 0, 0);
    blur(half[0], quarter, 0, 0);
    blur(quarter, eighth[0], 0, 0);
    blur(eighth[0], eighth[1], step, 0);
    blur(eighth[1], eighth[0], 0, step);
    blur(half[0], half[1], step, 0);
    blur(half[1], half[0], 0, step);

    showProgram.use();
    bindTexture(0, now);
    bindTexture(1, half[0]);
    bindTexture(2, eighth[0]);
    gl.uniform1i(showProgram.at('near'), 1);
    gl.uniform1i(showProgram.at('wide'), 2);
    gl.uniform1f(showProgram.at('dim'), dim);
    whole(null);
    light = [now, old];
  }

  /* -- The show -------------------------------------------------------------- */

  let sparks = [], flashes = [], time = 0, next = 0.15, dim = 0;

  const star = (x, y, vx, vy, life, color, size, depth, more) => {
    const p = { x, y, px: x, py: y, vx, vy, life, max: life, color, size, drag: 2.4, fall: 0.55, rocket: '',
      split: false, crackle: false, strobe: false, tail: false, depth };
    sparks.push(more ? Object.assign(p, more) : p);
  };

  function launch() {
    const depth = u(0.55, 1.2);                                          // far .. near
    const top = u(0.1, 0.42) * H + (1.2 - depth) * H * 0.12;             // far ones burst a bit lower
    star(u(0.12, 0.88) * W, H + 5, u(-30, 30) * scale, -Math.sqrt(2 * GRAVITY * scale * (H - top)), 6, GOLD, 2 * scale * depth, depth,
      { rocket: SHELLS[Math.floor(Math.random() * SHELLS.length)], drag: 0, fall: 1 });
  }

  function burst(x, y, kind, depth) {
    const s = scale * depth;
    const pick = () => PALETTE[Math.floor(Math.random() * PALETTE.length)];
    const c = pick(), c2 = pick(), speed = u(380, 520) * s;
    flashes.push({ x, y, age: 0, radius: u(110, 170) * s });
    // even over a sphere, seen from the side: a full round shell
    const ball = (n, v, slow, life, color, size, more) => {
      for (let i = 0; i < n; i++) {
        const z = u(-1, 1), a = u(0, Math.PI * 2), r = Math.sqrt(1 - z * z), vv = v * u(slow, 1.05);
        star(x, y, Math.cos(a) * r * vv, Math.sin(a) * r * vv, u(life[0], life[1]), color, size * s, depth,
          more || { strobe: Math.random() < 0.25 });
      }
    };
    if (kind === 'peony') {
      if (Math.random() < 0.35) {
        ball(110, speed, 0.9, [1.5, 2.2], c, 2.1);
        ball(60, speed * 0.5, 0.9, [1.2, 1.7], c2, 1.9);
      } else {
        ball(150, speed, 0.9, [1.6, 2.3], c, 2.1);
      }
    } else if (kind === 'willow') {
      ball(130, speed * 0.8, 0.9, [3.4, 4.6], GOLD, 1.7, { drag: 2, fall: 0.32 });
    } else if (kind === 'crossette') {
      for (let k = 0; k < 16; k++) {
        const a = k / 16 * Math.PI * 2 + u(-0.1, 0.1);
        star(x, y, Math.cos(a) * speed * 0.8, Math.sin(a) * speed * 0.8, u(0.55, 0.75), c, 2.6 * s, depth, { split: true, drag: 1.6 });
      }
    } else {
      ball(160, speed * 0.85, 0.85, [1.8, 2.6], [1, 0.9, 0.7], 1.5, { crackle: true, fall: 0.45 });
    }
  }

  function step(dt) {
    time += dt;
    if (time < LENGTH) {
      next -= dt;
      if (next <= 0) {
        const finale = time > LENGTH * 0.8;
        let volley = finale ? 3 + Math.floor(Math.random() * 3) : Math.random() < 0.3 ? 2 : 1;
        while (volley--) launch();
        next = finale ? u(0.22, 0.45) : u(0.55, 1.3);
      }
    }
    const before = sparks;
    sparks = [];                                                         // what is born now is moved from the next frame on
    const alive = [];
    for (const p of before) {
      p.px = p.x;
      p.py = p.y;
      const k = Math.exp(-p.drag * dt), d = p.depth;
      p.vx *= k;
      p.vy = p.vy * k + GRAVITY * scale * p.fall * dt;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.life -= dt;
      if (p.rocket) {
        p.x += Math.sin(p.y * 0.05) * 0.3 * scale;                       // a little wobble
        for (let i = 0; i < 3; i++) {
          star(p.x, p.y, u(-25, 25) * scale, u(20, 90) * scale, u(0.25, 0.6), GOLD, 1.1 * scale * d, d, { tail: true, drag: 3 });
        }
        if (p.vy >= -25 * scale) {
          burst(p.x, p.y, p.rocket, d);
          p.life = 0;
        }
      } else if (p.split && p.life <= 0) {
        const base = Math.atan2(p.vy, p.vx) + Math.PI / 4, v = 230 * scale * d;
        for (let q = 0; q < 4; q++) {
          const a = base + q * Math.PI / 2;
          star(p.x, p.y, Math.cos(a) * v, Math.sin(a) * v, u(0.8, 1.1), p.color, 1.9 * scale * d, d);
        }
        flashes.push({ x: p.x, y: p.y, age: 0, radius: 35 * scale * d });
      } else if (p.crackle && p.life <= 0) {                              // pops into a tiny white crackle
        for (let i = 0; i < 3; i++) {
          const a = u(0, Math.PI * 2), v = u(30, 80) * scale * d;
          star(p.x, p.y, Math.cos(a) * v, Math.sin(a) * v, u(0.08, 0.18), WHITE, 1.2 * scale * d, d, { drag: 6 });
        }
      }
      if (p.life > 0 && p.y < H + 40) alive.push(p);
    }
    sparks = alive.concat(sparks);
    flashes.forEach(f => { f.age += dt; });
    flashes = flashes.filter(f => f.age < 0.35);
  }

  // How a star looks now: its colour goes to tint, its brightness (0..1) is returned
  function glow(p) {
    const t = 1 - clamp(p.life / p.max, 0, 1);                           // 0 at birth .. 1 at death
    const plain = p.tail || p.rocket;
    const hot = plain ? 1 : Math.min(1, t / 0.12), ember = clamp((t - 0.65) / 0.35, 0, 1);
    for (let i = 0; i < 3; i++) {
      const c = 1 + (p.color[i] - 1) * hot;
      tint[i] = c + ([1, 0.68, 0.28][i] - c) * ember;
    }
    let b = Math.pow(1 - t, 0.7) * (0.55 + 0.45 * Math.min(1, p.depth)) * (plain ? 1 : Math.min(1, (p.max - p.life) / 0.07));
    if (p.strobe && t > 0.55 && Math.sin(time * 22 + p.x * 0.13) <= 0) b *= 0.1;
    if (p.crackle && Math.sin(time * 31 + p.x * 0.7 + p.y * 0.3) <= -0.2) b *= 0.2;
    return b;
  }

  /* -- On the page ------------------------------------------------------------ */

  const both = (en, ru) => `<span class="lang-en">${en}</span><span class="lang-ru">${ru}</span>`;
  const box = document.createElement('div');
  box.className = 'fireworks';
  canvas.setAttribute('aria-hidden', 'true');
  const greeting = document.createElement('p');
  greeting.className = 'fireworks-greeting';
  greeting.innerHTML = both('Happy New Year!', 'С Новым годом!');
  const button = document.createElement('button');
  button.type = 'button';
  button.className = 'fireworks-end';
  button.innerHTML = both('End the fireworks', 'Завершить салют')
    + '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" aria-hidden="true"><path d="M5 5l14 14M19 5 5 19"/></svg>';
  box.append(canvas, ...(greet ? [greeting] : []), button);

  let running = true;
  const remove = () => {
    running = false;
    window.somovFireworks = null;                                        // the button can start it again
    window.removeEventListener('resize', resize);
    document.removeEventListener('keydown', onKey);
    box.remove();
    const lose = gl.getExtension('WEBGL_lose_context');                  // give the video memory back at once
    if (lose) lose.loseContext();
  };
  const end = () => {
    if (box.classList.contains('is-ending')) return;
    box.classList.add('is-ending');                                      // fades out (CSS), the page is free already
    setTimeout(remove, 400);
  };
  const onKey = event => { if (event.key === 'Escape') end(); };
  button.addEventListener('click', end);
  canvas.addEventListener('webglcontextlost', () => { if (running) remove(); });

  let last = 0, frames = 0, spent = 0;
  function loop(now) {
    if (!running) return;
    requestAnimationFrame(loop);
    const gap = last ? now - last : 16;
    if (gap < 10.5) return;                                              // fast screens: every second or third frame, 60-90 a second
    last = now;
    // Too slow for this device: a smaller picture, twice at most (a pause in a hidden tab does not count)
    if (gap < 250) { frames++; spent += gap; }
    if (frames === 45) {
      if (spent / frames > 28 && quality > 0.5) { quality *= 0.7; resize(); }
      frames = spent = 0;
    }
    const dt = Math.min(gap / 1000, 0.05);
    step(dt);
    const done = time >= LENGTH && !sparks.length && !flashes.length;
    dim += ((done ? 0 : DIM) - dim) * (1 - Math.exp(-dt / 0.32));
    greeting.style.opacity = greet && time < 6 ? Math.min(1, time) * (1 - clamp((time - 4.5) / 1.5, 0, 1)) : 0;
    draw(dt);
    if (done && dim < 0.02) end();
  }

  window.somovFireworks = { end };
  document.body.prepend(box);
  resize();
  window.addEventListener('resize', resize);
  document.addEventListener('keydown', onKey);
  requestAnimationFrame(loop);
})();
