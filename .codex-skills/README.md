# .codex-skills — Codex 스킬

`.skills/` 의 Codex 판이다. 규칙을 바꾸면 양쪽을 같이 고친다.

`~/.agents/skills/<name>` 에서 각 폴더로 심볼릭 링크를 건다. 같은 이름이 이미 있으면 덮어쓰지 말고 비교한다. 위키 경로가 `~/llm-wiki` 가 아니면 `LLM_WIKI` 를 설정한다.

```bash
WIKI="${LLM_WIKI:-$HOME/llm-wiki}"
mkdir -p ~/.agents/skills
ln -s "$WIKI/.codex-skills/wiki-push"        ~/.agents/skills/wiki-push
ln -s "$WIKI/.codex-skills/wiki-push-source" ~/.agents/skills/wiki-push-source
ln -s "$WIKI/.codex-skills/wiki-ask"         ~/.agents/skills/wiki-ask
```
