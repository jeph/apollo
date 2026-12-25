// Draws canvas.voice-orb. One unit is the bubble's radius, and the canvas reaches 2.1 of them each way.
const orbReach = 2.1;
const drawVoiceOrbs = (() => {
  const source = `#version 300 es
precision highp float;
uniform float side, time, flow, swirl, sway, voice, jelly;
uniform float listening, speaking;
uniform float lantern, ribbons, petals, blush, spark, icon;
out vec4 result;

float pool(vec2 p, vec2 center, float tightness) { vec2 d = p - center; return exp(-tightness * dot(d, d)); }
mat2 turn(float a) { return mat2(cos(a), -sin(a), sin(a), cos(a)); }
float fall(float full, float gone, float x) { return 1. - smoothstep(full, gone, x); }

float peaks(float a) {
  float one = pow(.5 + .5 * sin(a * 9. + time * 4.4), 1.3) * (.65 + .35 * sin(a * 2. - time * 3.1));
  float other = pow(.5 + .5 * sin(a * 7. - time * 5.6 + 1.7), 1.3) * (.65 + .35 * sin(a * 3. + time * 2.3));
  return listening * voice * (.33 * one + .3 * other - .1);
}
float outline(float a) {
  float still = .075 * sin(a * 2. + time * .3 + .4) + .055 * sin(a * 3. - time * .4 + 1.1) + .018 * sin(a * 5. + time * .5);
  float busy = max(listening, speaking) * voice;
  return sqrt(1. + still * (1. - .9 * petals) + .27 * petals * (1. - .7 * busy) * sin(a * 5. + time * .5));
}
float ribbon(vec2 at, float speed, float shift, float wide) {
  float height = (.2 + .45 * voice) * cos(clamp(at.x, -1., 1.) * 1.35);
  return exp(-pow((at.y - height * sin(at.x * 3.3 + time * speed + shift)) / wide, 2.));
}
float star(vec2 at, float reach) { return pow(abs(at.x) + .001, .66) + pow(abs(at.y) + .001, .66) - pow(reach, .66); }
float bar(vec2 at, float x, float tall) { return length(vec2(at.x - x, max(abs(at.y) - tall, 0.))) - .036; }
vec4 over(vec4 top, vec4 under) { return top + under * (1. - top.a); }

void main() {
  vec2 seen = (gl_FragCoord.xy / side * 2. - 1.) * ${orbReach.toFixed(2)};
  float hearing = listening * voice;
  float talking = speaking * voice;
  float breath = .5 + .5 * sin(time * 1.8);
  float size = .96;
  float tall = 1. + speaking * jelly;
  vec2 p = seen / vec2(1. / tall, tall);
  float angle = atan(p.y, p.x);
  float smoothly = size * outline(angle);
  float radius = smoothly + size * peaks(angle);
  float d = length(p) - radius;
  float r = length(p) / radius;
  float pixel = max(fwidth(d), .001);
  float body = fall(-pixel, pixel, d);

  vec2 q = p / smoothly;
  float reach = length(q);
  q = turn(swirl + sway * (1.3 - reach)) * q;
  vec2 eye = .24 * vec2(sin(flow * 1.1 + 2.), cos(flow));
  vec2 lean = q - eye;
  q = eye + turn(2.6 * exp(-1.3 * dot(lean, lean))) * lean;
  q += .12 * sin(q.yx * vec2(2.2, -2.6) + q * 1.1 + vec2(1.3, -1.7) * flow);
  float drift = .45 * sin(flow * .4);
  float a = pool(q, vec2(drift, .74), 3.4) + pool(q, vec2(-.3, -.76), 4.4);
  float b = pool(q, vec2(.68, -.1), 2.3) + pool(q, vec2(-.74, drift), 3.7);
  vec3 base = mix(vec3(.33, .52, .98), vec3(.69, .42, .95), blush);
  vec3 second = mix(vec3(.72, .49, .97), vec3(.93, .53, .9), blush);
  vec3 third = mix(vec3(.99, .71, .88), vec3(1., .77, .9), blush);
  vec3 deep = mix(vec3(.25, .17, .58), vec3(.42, .2, .66), blush);
  vec3 glow = vec3(.74, .58, .97);
  vec3 color = mix(base, second, smoothstep(.24, .74, a));
  color = mix(color, third, smoothstep(.4, .82, b));
  color = mix(color, deep, .55 * fall(.3, .6, b) * fall(.2, 1.1, r));

  vec2 up = p / smoothly;
  vec3 streams = mix(base, deep, .35 + .35 * smoothstep(-.8, .8, up.y));
  streams = mix(streams, second, .95 * ribbon(up + vec2(0., .2), 1.3, 0., .24));
  streams = mix(streams, third, ribbon(up - vec2(0., .1), -1.7, 1.4, .17));
  streams = mix(streams, vec3(1., .9, .97), .85 * ribbon(up, 2.1, 3.1, .07));
  color = mix(color, streams, ribbons);

  color = mix(color, color * color, .35 * smoothstep(.2, .85, r) * fall(.85, 1.05, r));
  color = mix(color, vec3(.3, .2, .72), .5 * lantern * smoothstep(.2, .8, r));
  float burning = (.7 + .3 * breath + .3 * max(hearing, talking)) * exp(-8. * dot(up, up));
  color = mix(color, vec3(1., .9, .97), lantern * min(1., 1.15 * burning));
  color *= 1. + .16 * max(hearing, talking);
  color = mix(color, vec3(.79, .71, 1.), .8 * pow(clamp(r, 0., 1.), 7.));
  vec2 shine = (p / radius - vec2(-.36, .48)) * mat2(.8, .6, -.6, .8);
  color += .75 * fall(0., .34, length(shine * vec2(.75, 1.5)));

  float lit = .6 * hearing + .45 * talking + lantern * (.2 + .25 * breath);
  vec4 image = vec4(glow, 1.) * lit * pow(1. - clamp(d / .55, 0., 1.), 2.);
  image = over(vec4(clamp(color, 0., 1.), 1.) * body, image);

  // The same dark disc as the crossed-out microphone of a muted call.
  float soft = 2. * fwidth(seen.x);
  image = over(vec4(.118, .118, .18, 1.) * .8 * icon * fall(-soft, soft, length(seen) - .5), image);
  float beat = max(hearing, talking);
  float wave = 1e3;
  for (int i = -2; i <= 2; i++) {
    float n = float(i);
    float rest = i == 0 ? .2 : abs(n) == 1. ? .11 : .04;
    wave = min(wave, bar(seen, n * .125, rest * (.8 + .75 * beat * (.6 + .4 * sin(time * 11. + n * 2.1)))));
  }
  image = over(vec4(1.) * icon * fall(-soft, soft, wave), image);

  // The star of Apollo's logo, cut out of the bubble as it is there.
  vec2 corner = seen - vec2(-.7, .74);
  float twinkle = .9 + .1 * breath;
  image *= 1. - spark * fall(-.02, .02, star(corner, .56 * twinkle));
  vec3 gem = mix(vec3(.63, .4, .97), vec3(.98, .68, .9), smoothstep(-.3, .3, corner.y + corner.x));
  image = over(vec4(gem, 1.) * spark * fall(-.03, .03, star(corner, .4 * twinkle)), image);
  result = image;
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
  const looks = ['lantern', 'ribbons', 'petals', 'blush', 'spark', 'icon'];
  const weights = ['listening', 'speaking', ...looks];
  const numbers = [...weights, 'side', 'time', 'flow', 'swirl', 'sway', 'voice', 'jelly'];
  const spots = Object.fromEntries(numbers.map(name => [name, where(name)]));
  const states = new WeakMap();
  const near = (rate, seconds) => 1 - Math.exp(-rate * seconds);

  function advance(state, data, level, time, elapsed) {
    const target = Object.fromEntries(weights.map(name => [name, 0]));
    target.listening = data.phase === 'listen' ? 1 : 0;
    target.speaking = data.phase === 'talk' ? 1 : 0;
    if (data.phase !== 'text') target[data.look] = 1;
    weights.forEach(name => { state[name] += (target[name] - state[name]) * near(7, elapsed); });

    const heard = data.phase === 'listen' || data.phase === 'talk' ? level : 0;
    state.voice += (heard - state.voice) * near(heard > state.voice ? 24 : 9, elapsed);

    const pull = (state.speaking * (.6 * state.voice - .15) - state.jelly) * 380 - state.jellySpeed * 17;
    state.jellySpeed += pull * elapsed;
    state.jelly += state.jellySpeed * elapsed;

    const calm = data.phase === 'text' || data.phase === 'idle';
    const { surge, sway } = sloshing(time);
    state.sway = calm ? sway : 0;
    const step = elapsed * (1 + (calm ? surge : 1.6 * state.voice));
    state.flow = (state.flow + (calm ? .22 : .43) * step) % loop;
    state.swirl = (state.swirl + (calm ? .18 : .39) * step) % turn;
  }

  return (time, elapsed, level) => {
    document.querySelectorAll('canvas.voice-orb').forEach(canvas => {
      let state = states.get(canvas);
      if (!state) {
        state = { ...Object.fromEntries(weights.map(name => [name, 0])), flow: 3, swirl: .6, voice: 0, jelly: 0, jellySpeed: 0 };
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
      gl2.clear(gl2.COLOR_BUFFER_BIT);
      gl2.drawArrays(gl2.TRIANGLES, 0, 3);
      const context = canvas.getContext('2d');
      context.clearRect(0, 0, side, side);
      context.drawImage(pane, 0, pane.height - side, side, side, 0, 0, side, side);
    });
  };
})();
