import { describe, expect, it } from 'vitest'
import { buildAdvancedForm, buildAdvancedSystemConfig } from '../useAdvancedPreference'
import { buildGeneralForm, transformGeneralForStore } from '../useGeneralPreference'
import { createDefaultAppConfig } from '@shared/utils/configHydration'
import { LINUX_TEMP_FILES_DIR } from '@shared/constants'

describe('Advanced preference ownership', () => {
  it('sends the RPC options and the download cache to the engine', () => {
    const form = buildAdvancedForm({ ...createDefaultAppConfig(), tempFilesDir: ' /fast/inprogress ' })
    expect(buildAdvancedSystemConfig(form)).toEqual({
      'rpc-listen-port': String(form.rpcListenPort),
      'allow-remote-access': String(form.allowRemoteAccess),
      'rpc-secret': form.rpcSecret,
      'temp-files-dir': '/fast/inprogress',
    })
    expect(form).not.toHaveProperty('clipboardEnable')
  })

  it('stages downloads on the fast drive by default on Linux', () => {
    const expected = /\blinux\b/i.test(navigator.userAgent) ? LINUX_TEMP_FILES_DIR : ''
    expect(createDefaultAppConfig().tempFilesDir).toBe(expected)
    expect(LINUX_TEMP_FILES_DIR).toBe('/mnt/FAST/rayburst/inprogress')
  })
})

describe('General preference ownership', () => {
  it('persists the flattened clipboard switches as the clipboard object', () => {
    const form = buildGeneralForm(createDefaultAppConfig())
    const stored = transformGeneralForStore({ ...form, clipboardSftp: false })
    expect(stored.clipboard).toMatchObject({ sftp: false })
    expect(stored).not.toHaveProperty('clipboardSftp')
    expect(stored).not.toHaveProperty('extensionDownloadBehavior')
    expect(stored.taskNotification).toBe(form.taskNotification)
    expect(stored).not.toHaveProperty('proxy')
  })
})
