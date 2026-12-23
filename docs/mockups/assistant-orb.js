const vertex = 'attribute vec2 at; void main() { gl_Position = vec4(at, 0., 1.); }';
const fragment = `
precision highp float;
uniform float side, time, flow, swirl, listening, working, speaking, unread;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * f * (f * (f * 6. - 15.) + 10.);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x), f.y);
}
float cloud(vec2 p) { return noise(p) * .74 + noise(p * 1.9 + 7.) * .26; }
mat2 turn(float a) { return mat2(cos(a), -sin(a), sin(a), cos(a)); }
float melt(float a, float b, float k) {
  float h = clamp(.5 + .5 * (b - a) / k, 0., 1.);
  return mix(b, a, h) - k * h * (1. - h);
}

void main() {
  vec2 p = gl_FragCoord.xy / side * 2. - 1.;
  float angle = atan(p.y, p.x);
  float heard = listening * (.35 + .65 * noise(vec2(time * 4.2, 1.)));
  float said = speaking * (.3 + .7 * noise(vec2(time * 5.5, 9.)));
  float edge = .012 * sin(angle * 2. + time * 1.1) + .009 * sin(angle * 3. - time * .8)
    + heard * (.055 * sin(angle * 2. + time * 3.1) + .04 * sin(angle * 3. - time * 4.3));
  float radius = .6 * (1. + .015 * sin(time * 1.5) + .07 * heard + .06 * said - .05 * working);
  float d = length(p) - radius * (1. + edge);
  vec2 drop = vec2(.53, .5) * mix(.5, 1., unread) + .015 * vec2(sin(time * 1.3), cos(time * 1.7));
  d = mix(d, melt(d, length(p - drop) - .15 * unread, .09), smoothstep(0., .1, unread));

  vec2 q = p / radius;
  float r = length(q);
  q = turn(swirl + working * (1.3 - r) * 2.4) * q;
  vec2 warp = vec2(cloud(q * .9 + flow), cloud(q * .9 - flow + 5.));
  float a = cloud(q * .8 + warp * 2.1 + flow * .5);
  float b = cloud(q * .95 - warp * 1.9 - flow * .4 + 11.);
  vec3 color = mix(vec3(.33, .52, .98), vec3(.72, .49, .97), smoothstep(.24, .74, a));
  color = mix(color, vec3(.99, .71, .88), smoothstep(.4, .82, b));
  color = mix(color, vec3(.25, .17, .58), .55 * smoothstep(.6, .3, b) * smoothstep(1.1, .2, r));
  color += speaking * (.1 + .2 * said) * sin(r * 15. - time * 9.) * smoothstep(1.05, .25, r);
  color = mix(color, color * color, .35 * smoothstep(.2, .85, r) * smoothstep(1.05, .85, r));
  color = mix(color, vec3(.79, .71, 1.), .8 * pow(clamp(r, 0., 1.), 7.));
  color += .75 * smoothstep(.34, 0., length((p / radius - vec2(-.36, .48)) * mat2(.8, .6, -.6, .8) * vec2(.75, 1.5)));
  vec2 bead = (p - drop) / .15;
  vec3 pearl = mix(vec3(.97, .6, .84), vec3(1., .9, .97), smoothstep(.8, -.5, length(bead - vec2(-.3, .35))));
  color = mix(color, pearl, smoothstep(1.35, .85, length(bead)) * unread);

  float pixel = 2.4 / side;
  float body = 1. - smoothstep(-pixel, pixel, d);
  float halo = .42 * (heard + said) * exp(-max(d, 0.) * 13.) * smoothstep(1., .8, length(p));
  float alpha = max(body, halo);
  gl_FragColor = vec4(mix(vec3(.74, .58, .97), clamp(color, 0., 1.), body) * alpha, alpha);
}`;

const moods = {
  resting: { speed: .16, spin: .05 },
  listening: { listening: 1, speed: .45, spin: .15 },
  working: { working: 1, speed: .5, spin: 2.6 },
  speaking: { speaking: 1, speed: .4, spin: .2 },
  unread: { unread: 1, speed: .16, spin: .05 },
};
const channels = ['listening', 'working', 'speaking', 'unread', 'speed', 'spin'];
const glass = document.createElement('canvas');
glass.width = glass.height = 512;
const gl = glass.getContext('webgl', { premultipliedAlpha: true, preserveDrawingBuffer: true });
const program = gl.createProgram();
for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
  const shader = gl.createShader(type);
  gl.shaderSource(shader, source);
  gl.compileShader(shader);
  if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader));
  gl.attachShader(program, shader);
}
gl.linkProgram(program);
gl.useProgram(program);
gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
gl.enableVertexAttribArray(0);
gl.bindAttribLocation(program, 0, 'at');
gl.linkProgram(program);
gl.useProgram(program);
gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
const uniforms = Object.fromEntries(['side', 'time', 'flow', 'swirl', 'listening', 'working', 'speaking', 'unread']
  .map(name => [name, gl.getUniformLocation(program, name)]));
const motion = new WeakMap();

function drawOrbs(time, elapsed) {
  document.querySelectorAll('canvas.orb').forEach(canvas => {
    const target = { listening: 0, working: 0, speaking: 0, unread: 0, ...moods[canvas.dataset.mood] };
    let state = motion.get(canvas);
    if (!state) {
      state = { ...target, flow: 3, swirl: .6 };
      motion.set(canvas, state);
    }
    const ease = 1 - Math.exp(-elapsed * 7);
    channels.forEach(name => { state[name] += (target[name] - state[name]) * ease; });
    state.flow += state.speed * elapsed;
    state.swirl += state.spin * elapsed;
    const side = Math.min(glass.width, Math.round(canvas.clientWidth * 2));
    if (!side) return;
    if (canvas.width !== side) canvas.width = canvas.height = side;
    gl.viewport(0, 0, side, side);
    gl.uniform1f(uniforms.side, side);
    gl.uniform1f(uniforms.time, time);
    ['flow', 'swirl', 'listening', 'working', 'speaking', 'unread'].forEach(name => gl.uniform1f(uniforms[name], state[name]));
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    const context = canvas.getContext('2d');
    context.clearRect(0, 0, side, side);
    context.drawImage(glass, 0, glass.height - side, side, side, 0, 0, side, side);
  });
}

const still = matchMedia('(prefers-reduced-motion: reduce)');
let last = 0;
function tick(now) {
  const time = still.matches ? 2 : now / 1000;
  drawOrbs(time, still.matches ? 1 : Math.min(.05, time - last));
  last = time;
  requestAnimationFrame(tick);
}
requestAnimationFrame(tick);
