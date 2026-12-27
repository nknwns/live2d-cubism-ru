from pathlib import Path
import tempfile
import unittest
from zipfile import ZipFile

from engine import build_overlay, read_json, synchronize, write_json

EDITOR = "res/i18n/I18N_cubism3.txt"
CORE = "res/i18n/I18N_core3.txt"


class LocaleUpdates(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.jar = root / "editor.jar"
        self.memory = root / "memory.json"
        self.pending = root / "pending.json"
        self.key = f"{EDITOR}:CUB3-101:1"

    def snapshot(self, entries):
        with ZipFile(self.jar, "w") as archive:
            archive.writestr(EDITOR, entries)
            archive.writestr(CORE, "COR3-3=File\n")

    def test_only_changed_or_new_entries_need_attention(self):
        self.snapshot("CUB3-101=Example %s\nCUB3-102=File\n")
        synchronize(self.jar, self.memory, self.pending)
        queue = read_json(self.pending, {})
        self.assertEqual(list(queue), [self.key])
        queue[self.key]["target"] = "Пример %s"
        write_json(self.pending, queue)
        synchronize(self.jar, self.memory, self.pending, reviews=self.pending)
        self.assertEqual(read_json(self.pending, {}), {})

        self.snapshot("CUB3-101=Example %s\nCUB3-102=File\nCUB3-103=New example %d\n")
        memory, _ = synchronize(self.jar, self.memory, self.pending)
        self.assertEqual(memory[self.key]["target"], "Пример %s")
        self.assertEqual(list(read_json(self.pending, {})), [f"{EDITOR}:CUB3-103:1"])

        self.snapshot("CUB3-101=Changed example %d\nCUB3-102=File\n")
        memory, _ = synchronize(self.jar, self.memory, self.pending)
        self.assertEqual(memory[self.key]["target"], "Changed example %d")
        self.assertEqual(list(read_json(self.pending, {})), [self.key])

    def test_review_cannot_drop_format_tokens(self):
        self.snapshot("CUB3-101=Example %s\\n\n")
        synchronize(self.jar, self.memory, self.pending)
        queue = read_json(self.pending, {})
        queue[self.key]["target"] = "Пример"
        write_json(self.pending, queue)
        with self.assertRaisesRegex(ValueError, "формат"):
            synchronize(self.jar, self.memory, self.pending, reviews=self.pending)

    def test_context_corrects_existing_translation_without_changing_other_add_buttons(self):
        self.snapshot("CUB3-1317=Shaking influence\nCUB3-4345=Add\nCUB3-100=Add\n")
        seed = self.jar.with_name("old-locale.jar")
        with ZipFile(seed, "w") as archive:
            archive.writestr(EDITOR, "CUB3-1317=Потрясающий\nCUB3-4345=Добавить\nCUB3-100=Добавить\n")
        memory, _ = synchronize(self.jar, self.memory, seed_overlay=seed)
        self.assertEqual(memory[f"{EDITOR}:CUB3-1317:1"]["target"], "Сила раскачивания")
        self.assertEqual(memory[f"{EDITOR}:CUB3-4345:1"]["target"], "Add")
        self.assertEqual(memory[f"{EDITOR}:CUB3-100:1"]["target"], "Добавить")

    def test_overlay_preserves_duplicate_keys_and_resource_boundaries(self):
        self.snapshot("# example\r\nCUB3-101=File\r\nCUB3-101=Window\r\n")
        memory, _ = synchronize(self.jar, self.memory)
        overlay = self.jar.with_name("overlay.jar")
        build_overlay(self.jar, memory, overlay)
        with ZipFile(overlay) as generated:
            self.assertEqual(set(generated.namelist()), {EDITOR, CORE})
            self.assertEqual(
                generated.read(EDITOR).decode(), "# example\r\nCUB3-101=Файл\r\nCUB3-101=Окно\r\n"
            )
