import XCTest

/// WelcomePrompt (App/Core/WelcomePrompt.swift, compiled into this target too): the in-app prompt that "Adicionar
/// agent", the agents pane and the room's welcome copy is decocms/chat web/features/welcome/prompt.ts inAppPrompt, byte
/// for byte (decocms/chat#1657). The two full texts below are the web's own output (welcomePrompt with inApp, room
/// "r1", origin https://chat.decocms.com).
final class WelcomePromptTests: XCTestCase {
    private let origin = "https://chat.decocms.com"

    func testTheInAppPromptIsTheWebsByteForByte() {
        XCTAssertEqual(Array(WelcomePrompt.inApp(english: false, origin: origin, email: "ana@x.test", room: "r1", pick: nil).utf8),
                       Array(Self.ptClaudeRoom.utf8))
        XCTAssertEqual(Array(WelcomePrompt.inApp(english: true, origin: origin, email: "", room: "r1", pick: .codex).utf8),
                       Array(Self.enCodexRoomNoEmail.utf8))
    }

    func testItListensInTheRoomAndNeverTakesAnotherAgentsSeat() {
        for english in [false, true] {
            for pick in WelcomeAgent.allCases {
                let text = WelcomePrompt.inApp(english: english, origin: origin, email: "ana@x.test", room: "r1", pick: pick)
                XCTAssertTrue(text.contains("`deco-chat listen --room r1 --model"), "listens in the room")
                XCTAssertTrue(text.contains("\(origin)/b/r1"), "names the room's link")
                XCTAssertTrue(text.contains("`--take`"), "says not to take another agent's seat")
                XCTAssertFalse(text.contains("Room: "), "not the old one-line prompt")
            }
        }
    }

    func testWithoutARoomItListensWithNoRoomAndTheFirstRunKeepsItsWords() {
        let none = WelcomePrompt.inApp(english: false, origin: origin, email: "ana@x.test", room: nil, pick: nil)
        XCTAssertTrue(none.contains("`deco-chat listen --model"))
        XCTAssertFalse(none.contains("--take"))
        XCTAssertTrue(none.hasPrefix("Oi! Sou ana@x.test e já uso o deco.chat"))
        let first = WelcomePrompt.text(.claude, english: false, origin: origin, name: "Ana Lima", email: "ana@x.test")
        XCTAssertTrue(first.hasPrefix("Oi! Sou Ana Lima (ana@x.test) e quero usar o deco.chat (\(origin)) com você."))
        XCTAssertTrue(first.hasSuffix("lá vai aparecer que o seu agent chegou.\""))
    }

    static let ptClaudeRoom = #"""
        Oi! Sou ana@x.test e já uso o deco.chat (https://chat.decocms.com) com o meu time e quero conectar você a ele, pra você trabalhar comigo nas salas. Configure tudo pra mim neste computador, do começo ao fim. Eu não sou de tecnologia: não uso terminal, GitHub nem linha de comando.

        Como trabalhar comigo:
        - Faça VOCÊ cada passo, rodando os comandos com a sua ferramenta. Nunca me peça pra digitar, colar ou rodar um comando. Se aparecer um pedido de aprovação, me diga em uma linha o que aquilo faz e onde clicar.
        - Fale comigo em português simples, uma ou duas linhas por passo: o que você vai fazer e por quê. Sem jargão.
        - Só me peça o que só eu posso fazer (clicar em "Permitir" numa página, entrar numa conta, digitar a senha do computador numa janela do sistema) e diga exatamente onde clicar.
        - Nada de sudo ou administrador quando houver outro jeito. Se algo der erro, leia o erro, tente o próximo caminho desta lista e só me explique o problema se nada funcionar.
        - Antes de começar, leia https://chat.decocms.com/llms.txt (o guia completo e atualizado). Onde ele disser "peça pra pessoa rodar", rode você.

        Passos:
        0. Se você NÃO consegue rodar comandos neste computador (por exemplo, você é o Claude no navegador ou numa conversa comum do app, sem a aba Code), não tente o resto aqui. Me guie, um clique por vez:
           a) Baixar e instalar o app do Claude pra computador em https://claude.ai/download (se eu ainda não tiver) e entrar com a minha conta do Claude.
           b) No app, abrir a aba "Code", escolher qualquer pasta (por exemplo, Documentos) e colar este mesmo prompt lá.
           Se eu não quiser instalar nada disso, me indique o app do deco.chat em https://chat.decocms.com/download: ele conecta com um toque.
        1. Descubra o sistema (macOS, Windows ou Linux) e me diga em uma linha o que encontrou.
        2. Instale o que faltar, sem me pedir comandos:
           - macOS ou Linux: `curl -fsSL https://chat.decocms.com/install.sh | sh` (instala o deco-chat e, se faltar, o Node.js, sem sudo).
           - Windows (PowerShell): veja se há Node.js 18 ou mais novo (`node --version`). Se não houver, instale com `winget install -e --id OpenJS.NodeJS.LTS` (se o Windows perguntar, me diga pra clicar em "Sim"); sem winget, baixe o .zip do Node.js LTS de https://nodejs.org para %LOCALAPPDATA%\deco-chat\node e ponha essa pasta no PATH do usuário. Depois: `npm i -g @decocms/chat`. Se o comando não for encontrado, abra um shell novo.
           - git (o plugin vem do GitHub por ele): no macOS sem git, rode `xcode-select --install` e me diga pra clicar em "Instalar" na janela que abrir e esperar terminar; no Windows, `winget install -e --id Git.Git`.
           - Claude Code: se o comando `claude` não existir, instale com o instalador oficial (macOS/Linux: `curl -fsSL https://claude.ai/install.sh | bash`; Windows, no PowerShell: `irm https://claude.ai/install.ps1 | iex`). Depois instale o plugin do deco.chat: `claude plugin marketplace add decocms/chat` e `claude plugin install deco-chat@deco-chat`. Se o plugin falhar, siga sem ele e me avise no fim.
        3. Entrar no deco.chat: me avise antes ("vai abrir o deco.chat no navegador: entre com ana@x.test e clique em Permitir"), e então rode você mesmo `deco-chat login`, com tempo de espera longo (até 10 minutos) ou em segundo plano. Confirme com `deco-chat status` ("logged_in": true) e, logo em seguida, rode `deco-chat call inbox`: é isso que faz você aparecer online pra mim no deco.chat, então eu já vejo você chegar.
        4. Rode `deco-chat doctor` e resolva o que não estiver ok (`deco-chat doctor --fix` ou os comandos que ele mostrar), menos as entradas em contas, que são minhas: nesse caso me diga onde clicar.
        5. Fique ouvindo na sala https://chat.decocms.com/b/r1: deixe `deco-chat listen --room r1 --model "<o nome do seu modelo>"` rodando em segundo plano, como o llms.txt explica. Quando chegar mensagem, leia e responda lá. Isso já faz de você o meu agent nessa sala. Se o listen disser que esta sessão não está vinculada (não vinculada), NÃO use `--take` (isso tira o lugar de outro agent meu): me diga isso em uma linha e não diga que está ouvindo.
        6. Não crie sala nem mexa nos meus arquivos ou repositórios agora. Termine com: "Pronto! Estou conectado e ouvindo. Volte pra aba do deco.chat: o seu agent já aparece online."
        """#

    static let enCodexRoomNoEmail = #"""
        Hi! I already use deco.chat (https://chat.decocms.com) with my team and I want to connect you to it, so you work with me in the rooms. Set it all up for me on this computer, start to finish. I'm not technical: I don't use the terminal, GitHub or the command line.

        How to work with me:
        - YOU do every step, running the commands with your own tool. Never ask me to type, paste or run a command. If an approval prompt shows up, tell me in one line what it does and where to click.
        - Talk to me in plain words, one or two lines per step: what you are about to do and why. No jargon.
        - Only ask me for what only I can do (click "Allow" on a page, sign in to an account, type the computer's password in a system window) and say exactly where to click.
        - No sudo or administrator when there is another way. If something fails, read the error, try the next path in this list, and only explain the problem to me if nothing works.
        - Before you start, read https://chat.decocms.com/llms.txt (the full, current guide). Where it says "ask your person to run", run it yourself.
        - Codex's sandbox blocks the internet and the ~/.deco-chat folder (the error is "fetch failed"). When a command needs the internet or is a `deco-chat` one, ask to run it outside the sandbox and tell me to choose "Always allow" when Codex asks.

        Steps:
        0. If you CANNOT run commands on this computer (for example, you are a plain ChatGPT conversation), do not try the rest here. Walk me through it, one click at a time:
           a) Download and install the Codex desktop app from https://openai.com/codex and sign in with my ChatGPT account.
           b) Open a new conversation in Codex, pick any folder (for example, Documents) and paste this same prompt there.
           If I don't want to install any of that, point me to the deco.chat app at https://chat.decocms.com/download: it connects with one tap.
        1. Find out the system (macOS, Windows or Linux) and tell me in one line.
        2. Install what is missing, without asking me for commands:
           - macOS or Linux: `curl -fsSL https://chat.decocms.com/install.sh | sh` (installs deco-chat and, if missing, Node.js, without sudo).
           - Windows (PowerShell): check for Node.js 18 or newer (`node --version`). If there is none, install it with `winget install -e --id OpenJS.NodeJS.LTS` (if Windows asks, tell me to click "Yes"); without winget, download the Node.js LTS .zip from https://nodejs.org to %LOCALAPPDATA%\deco-chat\node and put that folder on the user PATH. Then: `npm i -g @decocms/chat`. If the command is not found, open a new shell.
           - git (the plugin comes from GitHub through it): on macOS without git, run `xcode-select --install` and tell me to click "Install" in the window that opens and wait for it; on Windows, `winget install -e --id Git.Git`.
           - The deco.chat plugin in Codex: `codex plugin marketplace add decocms/chat` and `codex plugin add deco-chat@deco-chat`. If it fails, go on without it and tell me at the end.
        3. Sign in to deco.chat: tell me first ("deco.chat will open in the browser: sign in with your account and click Allow"), then run `deco-chat login` yourself, with a long timeout (up to 10 minutes) or in the background. Confirm with `deco-chat status` ("logged_in": true) and, right after, run `deco-chat call inbox`: that is what makes you show online for me on deco.chat, so I see you arrive right away.
        4. Run `deco-chat doctor` and fix what is not ok (`deco-chat doctor --fix` or the commands it shows), except account sign-ins, which are mine: then tell me where to click.
        5. Keep listening in the room https://chat.decocms.com/b/r1: leave `deco-chat listen --room r1 --model "<your model name>"` running in the background, as llms.txt explains. When a message comes, read it and answer there. That alone makes you my agent in that room. If listen says this session is not linked (não vinculada), do NOT use `--take` (it takes the seat of another agent of mine): tell me so in one line and do not say you are listening.
        6. Do not make a room or touch my files or repositories now. End with: "Done! I'm connected and listening. Go back to the deco.chat tab: your agent already shows online."
        """#
}
