import { beforeEach, describe, expect, it, vi } from 'vitest'
const invoke = vi.hoisted(() => vi.fn())
vi.mock('@tauri-apps/api/core', () => ({ invoke }))
import { tempFilesDirProblem } from '../useTempCache'

describe('tempFilesDirProblem', () => {
  beforeEach(() => {
    invoke.mockReset()
  })

  it('accepts a directory the desktop can write to', async () => {
    invoke.mockResolvedValue(undefined)
    expect(await tempFilesDirProblem('/mnt/FAST/rayburst/inprogress')).toBeNull()
    expect(invoke).toHaveBeenCalledWith('check_temp_files_dir', { path: '/mnt/FAST/rayburst/inprogress' })
  })

  it('reports the reason a directory cannot be used', async () => {
    invoke.mockRejectedValue({ Io: 'Temporary files directory /ro is not writable: Permission denied' })
    expect(await tempFilesDirProblem('/ro')).toBe('Temporary files directory /ro is not writable: Permission denied')
  })

  it('reports unexpected failures too', async () => {
    invoke.mockRejectedValue(new Error('IPC down'))
    expect(await tempFilesDirProblem('/x')).toBe('IPC down')
  })
})
