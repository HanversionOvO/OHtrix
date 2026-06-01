// Engine-addon in-app test harness for the Motrix HarmonyOS port.
//
// Confirms the three things spawn could not do:
//   1. the aria2_engine.node (.so) loads inside the app sandbox (require by abs path)
//   2. it starts aria2's RPC server in-process
//   3. that RPC actually responds (real aria2.getVersion JSON-RPC call)
//
// Place at: web_engine/src/main/resources/resfile/resources/app/{main.js,package.json}
// The .node goes in:   electron/libs/arm64-v8a/aria2_engine.node
// On device it loads from the bundle libs path below.

const { app, BrowserWindow } = require('electron')
const fs = require('fs')
const path = require('path')
const http = require('http')

const ADDON = '/data/storage/el1/bundle/libs/arm64/aria2_engine.node'
const PORT = 16800
const SECRET = 'motrixtest'

const lines = []
const log = (s) => { lines.push(String(s)); try { console.log('[ENGINE-TEST] ' + s) } catch (_) {} }

function rpcGetVersion (cb) {
  const body = JSON.stringify({
    jsonrpc: '2.0', id: 'probe', method: 'aria2.getVersion', params: ['token:' + SECRET]
  })
  const req = http.request(
    { host: '127.0.0.1', port: PORT, path: '/jsonrpc', method: 'POST',
      headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) } },
    (res) => { let d = ''; res.on('data', c => (d += c)); res.on('end', () => cb(null, d)) })
  req.on('error', (e) => cb(e))
  req.setTimeout(4000, () => req.destroy(new Error('timeout')))
  req.write(body); req.end()
}

function writeResult () {
  try {
    const out = path.join(app.getPath('userData'), 'engine-test-result.txt')
    fs.mkdirSync(path.dirname(out), { recursive: true })
    fs.writeFileSync(out, lines.join('\n') + '\n')
    log('RESULT FILE: ' + out)
  } catch (e) { log('writeResult failed: ' + (e && e.message)) }
}

function showWindow () {
  try {
    const win = new BrowserWindow({ width: 880, height: 620, title: 'aria2 engine addon test' })
    const body = lines.join('\n').replace(/&/g, '&amp;').replace(/</g, '&lt;')
    win.loadURL('data:text/html;charset=utf-8,' +
      encodeURIComponent('<pre style="white-space:pre-wrap;font:13px/1.5 monospace;padding:14px">ENGINE ADDON TEST\n\n' + body + '</pre>'))
  } catch (e) { log('window failed: ' + (e && e.message)) }
}

app.whenReady().then(() => {
  log('platform=' + process.platform + ' arch=' + process.arch)

  let engine = null
  try {
    engine = require(ADDON)
    log('require addon OK: ' + ADDON)
  } catch (e) {
    log('require addon FAILED: ' + (e && e.message))
    writeResult(); showWindow(); return
  }

  try {
    const ok = engine.start({
      'rpc-listen-port': String(PORT),
      'rpc-secret': SECRET,
      dir: app.getPath('userData')
    })
    log('engine.start() returned: ' + ok)
  } catch (e) { log('engine.start() threw: ' + (e && e.message)) }

  setTimeout(() => {
    try { log('isRunning=' + engine.isRunning() + ' state=' + engine.state()) } catch (e) {}
    rpcGetVersion((err, data) => {
      if (err) log('RPC aria2.getVersion FAILED: ' + (err && err.message))
      else log('RPC aria2.getVersion OK: ' + String(data).slice(0, 400))
      writeResult(); showWindow()
    })
  }, 1500)
})

app.on('window-all-closed', () => app.quit())
