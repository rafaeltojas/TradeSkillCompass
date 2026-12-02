"""Copy each version's player notes to its published GitHub release."""
import json
import os
from pathlib import Path
import re
import subprocess


START = "<!-- player-notes:start -->"
END = "<!-- player-notes:end -->"


def version_notes(markdown):
    sections = re.split(r"(?m)^## (\d+\.\d+\.\d+)[ \t]*$", markdown)
    return {f"v{tag}": entry.strip() for tag, entry in zip(sections[1::2], sections[2::2])}


def release_body(existing, entry, repository):
    history = f"https://github.com/{repository}/blob/main/CHANGELOG.md"
    block = f"{START}\n{entry}\n\n[All updates]({history})\n{END}"
    before, marker, rest = existing.partition(START)
    if marker:
        _, end, after = rest.partition(END)
        if not end:
            raise ValueError("Unclosed player notes in existing release")
        return before + block + after
    return block + ("\n\n" + existing if existing else "")


def main():
    repository = os.environ["GITHUB_REPOSITORY"]
    notes = version_notes(Path("CHANGELOG.md").read_text(encoding="utf-8"))
    endpoint = f"repos/{repository}/releases"
    pages = json.loads(subprocess.check_output(
        ["gh", "api", "--paginate", "--slurp", f"{endpoint}?per_page=100"], text=True
    ))
    for page in pages:
        for release in page:
            tag = release["tag_name"]
            if release["draft"] or not notes.get(tag):
                continue
            existing = (release["body"] or "").replace("\r\n", "\n")
            updated = release_body(existing, notes[tag], repository)
            if updated != existing:
                subprocess.run(
                    ["gh", "api", "--method", "PATCH", f"{endpoint}/{release['id']}", "--input", "-"],
                    input=json.dumps({"body": updated}), text=True, stdout=subprocess.DEVNULL, check=True,
                )
                print(f"Updated {tag}")


if __name__ == "__main__":
    main()
