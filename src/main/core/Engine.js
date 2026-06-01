import { spawn } from 'node:child_process'
import { existsSync, writeFile, unlink, appendFileSync, readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import is from 'electron-is'

import logger from './Logger'
import { getI18n } from '../ui/Locale'
import {
  getEnginePidPath,
  getAria2BinPath,
  getAria2ConfPath,
  getSessionPath,
  getUserDataPath,
  getUserDownloadsPath,
  transformConfig
} from '../utils/index'

const { platform, arch } = process

export default class Engine {
  // ChildProcess | null
  static instance = null

  constructor (options = {}) {
    this.options = options

    this.i18n = getI18n()
    this.systemConfig = options.systemConfig
    this.userConfig = options.userConfig
  }

  start () {
    const pidPath = getEnginePidPath()
    logger.info('[Motrix] Engie pid path:', pidPath)

    if (this.instance) {
      return
    }

    const binPath = this.getEngineBinPath()
    const args = this.getStartArgs()
    const verbose = is.dev() || platform === 'openharmony'
    this.debugLog(`spawn: ${binPath} ${args.join(' ')}`)
    this.instance = spawn(binPath, args, {
      windowsHide: false,
      stdio: verbose ? 'pipe' : 'ignore'
    })
    this.instance.on('error', (err) => this.debugLog(`spawn error: ${err && err.message}`))
    this.instance.on('exit', (code, signal) => this.debugLog(`exit code=${code} signal=${signal}`))
    const pid = this.instance.pid ? this.instance.pid.toString() : 'unknown'
    this.debugLog(`spawned pid=${pid}`)
    this.writePidFile(pidPath, pid)

    this.instance.once('close', () => {
      try {
        unlink(pidPath, (err) => {
          if (err) {
            logger.warn(`[Motrix] Unlink engine process pid file failed: ${err}`)
          }
        })
      } catch (err) {
        logger.warn(`[Motrix] Unlink engine process pid file failed: ${err}`)
      }
    })

    if (verbose) {
      this.instance.stdout.on('data', (data) => {
        const s = data.toString()
        logger.log('[Motrix] engine stdout===>', s)
        this.debugLog(`stdout: ${s.trim()}`)
      })

      this.instance.stderr.on('data', (data) => {
        const s = data.toString()
        logger.log('[Motrix] engine stderr===>', s)
        this.debugLog(`stderr: ${s.trim()}`)
      })
    }
  }

  // On OHOS, aria2's stdio is normally discarded; mirror it to a debug file in
  // userData so we can see why the engine fails to come up. No-op elsewhere.
  debugLog (msg) {
    if (platform !== 'openharmony') {
      return
    }
    try {
      appendFileSync(resolve(getUserDataPath(), './aria2-debug.log'), `[${new Date().toISOString()}] ${msg}\n`)
    } catch (e) {
      // best effort, never let logging break the engine
    }
  }

  stop () {
    logger.info('[Motrix] engine.stop.instance')
    if (this.instance) {
      this.instance.kill()
      this.instance = null
    }
  }

  writePidFile (pidPath, pid) {
    writeFile(pidPath, pid, (err) => {
      if (err) {
        logger.error(`[Motrix] Write engine process pid failed: ${err}`)
      }
    })
  }

  getEngineBinPath () {
    const result = getAria2BinPath(platform, arch)
    const binIsExist = existsSync(result)
    if (!binIsExist) {
      logger.error('[Motrix] engine bin is not exist:', result)
      throw new Error(this.i18n.t('app.engine-missing-message'))
    }

    return result
  }

  getStartArgs () {
    const confPath = getAria2ConfPath(platform, arch)

    const sessionPath = getSessionPath()
    this.migrateSessionDownloadDir(sessionPath)
    const sessionIsExist = existsSync(sessionPath)

    // The conf ships in the app bundle on desktop and inside the HNP on
    // HarmonyOS; only pass --conf-path when it exists so a missing conf never
    // aborts engine startup.
    let result = [`--save-session=${sessionPath}`]
    if (existsSync(confPath)) {
      result = [`--conf-path=${confPath}`, ...result]
    }
    if (sessionIsExist) {
      result = [...result, `--input-file=${sessionPath}`]
    }

    const extraConfig = {
      ...this.systemConfig
    }
    const keepSeeding = this.userConfig['keep-seeding']
    const seedRatio = this.systemConfig['seed-ratio']
    if (keepSeeding || seedRatio === 0) {
      extraConfig['seed-ratio'] = 0
      delete extraConfig['seed-time']
    }

    if (platform === 'openharmony') {
      // enable-rpc lives only in aria2.conf on desktop; force it here (with
      // localhost-only binding, which is what works in the OHOS sandbox).
      extraConfig['enable-rpc'] = true
      extraConfig['rpc-listen-all'] = false
      // The OHOS aria2c is stock 1.37.0 (Motrix's desktop aria2 is patched): it
      // lacks metalink, so drop --follow-metalink, and it caps
      // max-connection-per-server at 16, so clamp it. Either otherwise aborts aria2.
      delete extraConfig['follow-metalink']
      if (Number(extraConfig['max-connection-per-server']) > 16) {
        extraConfig['max-connection-per-server'] = 16
      }
    }
    console.log('extraConfig===>', extraConfig)

    const extra = transformConfig(extraConfig)
    result = [...result, ...extra]

    return result
  }

  migrateSessionDownloadDir (sessionPath) {
    if (platform !== 'openharmony' || !existsSync(sessionPath)) {
      return
    }

    try {
      const oldDownloadDir = resolve(getUserDataPath(), './downloads')
      const content = readFileSync(sessionPath, 'utf8')
      if (!content.includes(oldDownloadDir)) {
        return
      }

      const next = content.split(oldDownloadDir).join(getUserDownloadsPath())
      writeFileSync(sessionPath, next)
      this.debugLog(`migrated session download dir: ${oldDownloadDir} -> ${getUserDownloadsPath()}`)
    } catch (err) {
      this.debugLog(`migrate session download dir failed: ${err && err.message}`)
    }
  }

  isRunning (pid) {
    try {
      return process.kill(pid, 0)
    } catch (e) {
      return e.code === 'EPERM'
    }
  }

  restart () {
    this.stop()
    this.start()
  }
}
