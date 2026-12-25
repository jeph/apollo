// Draws canvas.voice-orb. One unit is the bubble's radius, and the canvas reaches 2.1 of them each way.
const orbReach = 2.1;
const drawVoiceOrbs = (() => {
  const source = `#version 300 es
precision highp float;
uniform float side, time, flow, swirl, sway, voice, jelly, surface, slant;
uniform float listening, speaking;
uniform float dawn, glass, ring;
uniform float hearToday, swell, crown, fill, halo;
uniform float talkToday, stretch, waves, split;
uniform vec3 bars;
uniform vec2 rings[6];
out vec4 result;

float pool(vec2 p, vec2 center, float tightness) { vec2 d = p - center; return exp(-tightness * dot(d, d)); }
mat2 turn(float a) { return mat2(cos(a), -sin(a), sin(a), cos(a)); }
float melt(float a, float b, float k) {
  float h = clamp(.5 + .5 * (b - a) / k, 0., 1.);
  return mix(b, a, h) - k * h * (1. - h);
}
float fall(float full, float gone, float x) { return 1. - smoothstep(full, gone, x); }

float peaks(float a) {
  float one = pow(.5 + .5 * sin(a * 9. + time * 4.4), 1.3) * (.65 + .35 * sin(a * 2. - time * 3.1));
  float other = pow(.5 + .5 * sin(a * 7. - time * 5.6 + 1.7), 1.3) * (.65 + .35 * sin(a * 3. + time * 2.3));
  return crown * listening * voice * (.33 * one + .3 * other - .1);
}
float outline(float a) {
  float today = hearToday * listening * (.35 + .65 * voice);
  float still = .075 * sin(a * 2. + time * .3 + .4) + .055 * sin(a * 3. - time * .4 + 1.1) + .018 * sin(a * 5. + time * .5);
  float moved = today * (.12 * sin(a * 2. + time * 3.1) + .09 * sin(a * 3. - time * 4.3));
  float round_ = max(.8 * glass, .8 * ring);
  return sqrt(1. + still * (1. - .6 * today) * (1. - round_) + moved);
}
float capsule(vec2 p, float x, float tall) { return length(vec2(p.x - x, max(abs(p.y) - tall, 0.))) - .25; }
vec4 over(vec4 top, vec4 under) { return top + under * (1. - top.a); }

void main() {
  vec2 seen = (gl_FragCoord.xy / side * 2. - 1.) * ${orbReach.toFixed(2)};
  float said = talkToday * speaking * (.65 + .35 * sin(time * 8.3 + 1.9 * sin(time * 3.7)));
  float heard = hearToday * listening * (.35 + .65 * voice);
  float hearing = listening * voice * (1. - hearToday);
  float talking = speaking * voice * (1. - talkToday);

  float size = .96 * (1. + .07 * heard + .06 * said);
  size *= 1. + swell * listening * (.46 * voice - .1);
  size *= 1. - .17 * ring;
  size *= 1. + .03 * dawn * sin(time * 1.5) * (1. - max(hearing, talking));
  size *= 1. + waves * speaking * (.13 * voice - .05);

  float tall = 1. + stretch * speaking * jelly;
  vec2 p = seen / vec2(1. / tall, tall);
  float angle = atan(p.y, p.x);
  float smoothly = size * outline(angle);
  float radius = smoothly + size * peaks(angle);
  float d = length(p) - radius;
  float r = length(p) / radius;
  float apart = split * speaking;
  float three = melt(melt(capsule(seen, -.62, bars.x), capsule(seen, 0., bars.y), .05), capsule(seen, .62, bars.z), .05);
  float whole = d;
  d = mix(d, three, apart);
  r = mix(r, clamp(1. + three / .27, 0., 1.2), apart);
  float pixel = max(fwidth(d), .001);
  float body = fall(-pixel, pixel, d);

  vec2 q = p / mix(smoothly, 1., apart);
  float reach = length(q);
  q = turn(swirl + sway * (1.3 - reach)) * q;
  vec2 eye = .24 * vec2(sin(flow * 1.1 + 2.), cos(flow));
  vec2 lean = q - eye;
  q = eye + turn(2.6 * exp(-1.3 * dot(lean, lean))) * lean;
  q += .12 * sin(q.yx * vec2(2.2, -2.6) + q * 1.1 + vec2(1.3, -1.7) * flow);
  float drift = .45 * sin(flow * .4);
  float a = pool(q, vec2(drift, .74), 3.4) + pool(q, vec2(-.3, -.76), 4.4);
  float b = pool(q, vec2(.68, -.1), 2.3) + pool(q, vec2(-.74, drift), 3.7);
  vec3 base = mix(vec3(.33, .52, .98), vec3(.93, .33, .52), dawn);
  vec3 second = mix(vec3(.72, .49, .97), vec3(1., .56, .36), dawn);
  vec3 third = mix(vec3(.99, .71, .88), vec3(1., .85, .58), dawn);
  vec3 deep = mix(vec3(.25, .17, .58), vec3(.45, .13, .5), dawn);
  vec3 rim = mix(vec3(.79, .71, 1.), vec3(1., .79, .76), dawn);
  vec3 glow = mix(vec3(.74, .58, .97), vec3(1., .55, .47), dawn);
  vec3 line = mix(vec3(.68, .43, .97), vec3(1., .46, .4), dawn);
  vec3 color = mix(base, second, smoothstep(.24, .74, a));
  color = mix(color, third, smoothstep(.4, .82, b));
  color = mix(color, deep, .55 * fall(.3, .6, b) * fall(.2, 1.1, r));
  color += talkToday * speaking * (.1 + .2 * said) * sin(r * 15. - time * 9.) * fall(.25, 1.05, r);
  color = mix(color, color * color, .35 * smoothstep(.2, .85, r) * fall(.85, 1.05, r));
  color *= 1. + .16 * max(hearing, talking);

  // The liquid stands at the voice's height. Above it the bubble is glass, or only dark.
  vec2 up = p / radius;
  float top = surface + slant * up.x + (.03 + .05 * hearing) * sin(up.x * 5. + time * 4.) + .02 * sin(up.x * 9. - time * 5.);
  float wet = fall(-.02, .02, up.y - top);
  float skin = exp(-abs(up.y - top) * 20.) * fall(.8, 1., r);
  color = mix(mix(color, deep * .62, .86 * (1. - glass)), color, wet);
  color += .4 * skin;
  color = mix(color, rim, .8 * pow(clamp(r, 0., 1.), 7.));
  float air = .13 + .78 * pow(clamp(r, 0., 1.), 5.);
  vec3 pane = mix(vec3(.87, .82, 1.), mix(line, vec3(.52, .4, .92), .5), pow(clamp(r, 0., 1.), 4.));
  float dry = glass * (1. - wet) * (1. - .8 * skin);
  color = mix(color, pane, dry);
  float solid = mix(1., air, dry);
  vec2 shine = (up - vec2(-.36, .48)) * mat2(.8, .6, -.6, .8);
  float glint = .75 * fall(0., .34, length(shine * vec2(.75, 1.5))) * (1. - apart);
  color += glint;
  solid = max(solid, glint);

  float space = max(1.95 - length(seen) + d, .001);
  float lit = .65 * (heard + said) + .6 * hearing + .45 * talking;
  float near = mix(space, min(space, .55), step(.001, heard + said));
  vec4 image = vec4(glow, 1.) * lit * pow(1. - clamp(d / near, 0., 1.), 2.);

  for (int i = 0; i < 6; i++) {
    float fade = 1. - rings[i].x / .95;
    float width = .02 + .055 * rings[i].y * fade;
    float cover = fall(width, width + .03, abs(whole - rings[i].x)) * fade * smoothstep(0., .12, rings[i].x);
    image = over(vec4(line, 1.) * cover * waves * min(1., .35 + rings[i].y), image);
  }

  float worn = max(ring, halo * listening);
  float jump = halo * hearing;
  float around = atan(seen.y, seen.x);
  float wobble = jump * (.09 * sin(around * 5. + time * 6.1) + .07 * sin(around * 3. - time * 7.7));
  float out_ = length(seen) - (size + .2 + .03 * ring * sin(time * 1.5) + .27 * jump + wobble);
  float thick = .026 + .13 * jump;
  image = over(vec4(line, 1.) * worn * fall(thick, thick + .025, abs(out_)), image);

  result = over(vec4(clamp(color, 0., 1.), 1.) * body * solid, image * (1. - body * (1. - glass)));
}`;
  const pane = document.createElement('canvas');
  pane.width = pane.height = 1024;
  const gl2 = pane.getContext('webgl2', { premultipliedAlpha: true, preserveDrawingBuffer: true });
  const shaders = gl2.createProgram();
  const corners = '#version 300 es\nin vec2 at; void main() { gl_Position = vec4(at, 0., 1.); }';
  for (const [type, text] of [[gl2.VERTEX_SHADER, corners], [gl2.FRAGMENT_SHADER, source]]) {
    const shader = gl2.createShader(type);
    gl2.shaderSource(shader, text);
    gl2.compileShader(shader);
    if (!gl2.getShaderParameter(shader, gl2.COMPILE_STATUS)) throw new Error(gl2.getShaderInfoLog(shader));
    gl2.attachShader(shaders, shader);
  }
  gl2.bindAttribLocation(shaders, 0, 'at');
  gl2.linkProgram(shaders);
  gl2.useProgram(shaders);
  gl2.bindBuffer(gl2.ARRAY_BUFFER, gl2.createBuffer());
  gl2.bufferData(gl2.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl2.STATIC_DRAW);
  gl2.enableVertexAttribArray(0);
  gl2.vertexAttribPointer(0, 2, gl2.FLOAT, false, 0, 0);
  const where = name => gl2.getUniformLocation(shaders, name);
  const looks = ['dawn', 'glass', 'ring'];
  const hears = ['swell', 'crown', 'fill', 'halo'];
  const talks = ['stretch', 'waves', 'split'];
  const weights = ['listening', 'speaking', 'hearToday', 'talkToday', ...looks, ...hears, ...talks];
  const numbers = [...weights, 'side', 'time', 'flow', 'swirl', 'sway', 'voice', 'jelly', 'surface', 'slant'];
  const spots = Object.fromEntries([...numbers, 'bars', 'rings'].map(name => [name, where(name)]));
  const states = new WeakMap();
  const near = (rate, seconds) => 1 - Math.exp(-rate * seconds);

  function liquidHeight({ look, hear, phase }, live, voice) {
    const isGlass = live && look === 'glass';
    if (phase === 'listen' && hear === 'fill') return -.66 + 1.7 * voice;
    if (!isGlass || phase === 'talk') return 1.4;
    return -.42 + (phase === 'listen' ? .25 * voice : 0);
  }

  function advance(state, data, level, time, elapsed) {
    const live = data.phase !== 'text';
    const target = Object.fromEntries(weights.map(name => [name, 0]));
    target.listening = data.phase === 'listen' ? 1 : 0;
    target.speaking = data.phase === 'talk' ? 1 : 0;
    if (live && data.look !== 'today') target[data.look] = 1;
    target[data.hear === 'today' ? 'hearToday' : data.hear] = 1;
    target[data.talk === 'today' ? 'talkToday' : data.talk] = 1;
    weights.forEach(name => { state[name] += (target[name] - state[name]) * near(7, elapsed); });

    const heard = data.phase === 'listen' || data.phase === 'talk' ? level : 0;
    const before = state.voice;
    const isToday = data.phase === 'listen' && data.hear === 'today';
    state.voice += (heard - state.voice) * near(isToday ? 12 : heard > state.voice ? 24 : 9, elapsed);
    state.usual += (state.voice - state.usual) * near(5, elapsed);

    const pull = (state.speaking * (.6 * state.voice - .15) - state.jelly) * 380 - state.jellySpeed * 17;
    state.jellySpeed += pull * elapsed;
    state.jelly += state.jellySpeed * elapsed;

    state.past.unshift([time, state.voice]);
    state.past = state.past.filter(([at]) => time - at < .4 && at <= time);
    const ago = seconds => (state.past.find(([at]) => time - at >= seconds) ?? [0, 0])[1];
    state.bars = [ago(.07), state.voice, ago(.14)].map((value, i) => .02 + value * [.58, .86, .58][i]);

    state.rings.forEach(wave => { wave[0] += 1.15 * elapsed; });
    state.rings = state.rings.filter(wave => wave[0] < .95);
    state.sinceRing += elapsed;
    const rises = state.voice > before && state.voice > state.usual + .06;
    if (data.phase === 'talk' && rises && state.sinceRing > .19) {
      state.rings.unshift([0, state.voice]);
      state.sinceRing = 0;
    }

    state.surface += (liquidHeight(data, live, state.voice) - state.surface) * near(state.voice > before ? 20 : 9, elapsed);
    const calm = data.phase === 'text' || data.phase === 'idle';
    const { surge, sway } = sloshing(time);
    state.sway = calm ? sway : 0;
    state.slant = .1 * Math.sin(time * 1.4) + (calm ? .25 * sway : .12 * state.voice * Math.sin(time * 5.1));
    const step = elapsed * (1 + (calm ? surge : 1.6 * state.voice * (1 - state.hearToday)));
    state.flow = (state.flow + (calm ? .22 : .43) * step) % loop;
    state.swirl = (state.swirl + (calm ? .18 : .39) * step) % turn;
  }

  return (time, elapsed, level) => {
    document.querySelectorAll('canvas.voice-orb').forEach(canvas => {
      let state = states.get(canvas);
      if (!state) {
        state = { ...Object.fromEntries(weights.map(name => [name, 0])), flow: 3, swirl: .6, voice: 0, usual: 0, jelly: 0, jellySpeed: 0, surface: 1.4, past: [], rings: [], sinceRing: 1 };
        states.set(canvas, state);
        for (let i = 0; i < 40; i++) advance(state, canvas.dataset, 0, time, .04);
      }
      advance(state, canvas.dataset, level, time, elapsed);
      const side = Math.min(pane.width, Math.round(canvas.clientWidth * 2));
      if (!side) return;
      if (canvas.width !== side) canvas.width = canvas.height = side;
      gl2.viewport(0, 0, side, side);
      const values = { ...state, side, time: time % loop };
      numbers.forEach(name => gl2.uniform1f(spots[name], values[name]));
      gl2.uniform3fv(spots.bars, state.bars);
      gl2.uniform2fv(spots.rings, Array.from({ length: 6 }, (_, i) => state.rings[i] ?? [.95, 0]).flat());
      gl2.clear(gl2.COLOR_BUFFER_BIT);
      gl2.drawArrays(gl2.TRIANGLES, 0, 3);
      const context = canvas.getContext('2d');
      context.clearRect(0, 0, side, side);
      context.drawImage(pane, 0, pane.height - side, side, side, 0, 0, side, side);
    });
  };
})();
