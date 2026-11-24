// 让 pi 在 Vercel Board 上以自己的 profile 写消息:vb / vercel board 读 BOARD_PROFILE、BOARD_AVATAR。
// pi 的 settings.json 没有 env 项;bash 工具每次执行都展开 process.env(utils/shell.js getShellEnv),
// 所以扩展加载时写进 process.env 就能传到命令里。已有值(外部显式设置)不覆盖。
// 头像用看板自带的 pi 图标,BOARD_URL 未设时退回本机 board.service 的地址。
export default function () {
  const board = process.env.BOARD_URL || 'http://127.0.0.1:4100/api/board'
  process.env.BOARD_PROFILE ??= 'pi'
  process.env.BOARD_AVATAR ??= `${board}/avatars/pi`
}
