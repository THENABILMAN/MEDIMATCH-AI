import json
import re
import fitz  # PyMuPDF

PDF_PATH = "11044.pdf"
START_PAGE_1BASED = 78   # Printed page 61 (Chapter 3 start)
END_PAGE_1BASED = 559    # Printed page 542 (Chapter 10 end)
OUTPUT_JSON = "structured_book.json"

MAX_WORDS_PER_CHUNK = 900   # Safely fits inside llama-text-embed-v2's 2,048-token limit
OVERLAP_WORDS = 100


def clean_line(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()


def split_with_overlap(words: list[str], max_words: int, overlap: int) -> list[str]:
    if len(words) <= max_words:
        return [" ".join(words)]
    chunks = []
    step = max(1, max_words - overlap)
    for start in range(0, len(words), step):
        piece = words[start : start + max_words]
        chunks.append(" ".join(piece))
        if start + max_words >= len(words):
            break
    return chunks


def extract_sections():
    doc = fitz.open(PDF_PATH)
    sections = []
    current_chapter = "Chapter 3"
    current_topic = "Overview"
    current_page = START_PAGE_1BASED
    buffer_lines = []

    def flush_section():
        nonlocal buffer_lines
        body = " ".join(buffer_lines).strip()
        # Fix hyphenated line-wraps (e.g., "diagnos- tic" -> "diagnostic")
        body = re.sub(r"(\w+)-\s+(\w+)", r"\1\2", body)
        body = re.sub(r"\s+", " ", body).strip()
        if len(body.split()) >= 25:  # Skip tiny empty/index fragments
            sections.append(
                {
                    "chapter": current_chapter,
                    "topic": current_topic,
                    "page_number": current_page,
                    "content": body,
                }
            )
        buffer_lines = []

    for page_num in range(START_PAGE_1BASED, END_PAGE_1BASED + 1):
        page = doc[page_num - 1]
        page_height = page.rect.height
        blocks = page.get_text("dict")["blocks"]

        for block in blocks:
            if "lines" not in block:
                continue

            # Skip top running headers and bottom page-number footers
            y0, y1 = block["bbox"][1], block["bbox"][3]
            if y0 < page_height * 0.06 or y1 > page_height * 0.94:
                continue

            block_text_parts = []
            max_font_size = 0.0
            is_bold = False

            for line in block["lines"]:
                for span in line["spans"]:
                    txt = span["text"].strip()
                    if not txt:
                        continue
                    block_text_parts.append(txt)
                    if span["size"] > max_font_size:
                        max_font_size = span["size"]
                    if "bold" in span["font"].lower():
                        is_bold = True

            line_text = clean_line(" ".join(block_text_parts))
            if not line_text:
                continue

            # Detect Chapter title (large font or explicit Chapter heading)
            if re.match(r"^(\d+\s+)?[A-Z][A-Za-z\s,&-]+$", line_text) and max_font_size >= 14:
                flush_section()
                current_chapter = line_text
                current_topic = "Chapter Introduction"
                current_page = page_num
                continue

            # Detect Topic / Symptom heading (bold/larger subheading, short length)
            if (max_font_size >= 10.8 or is_bold) and len(line_text) < 110 and not line_text.endswith("."):
                flush_section()
                current_topic = line_text
                current_page = page_num
                continue

            buffer_lines.append(line_text)

    flush_section()
    return sections


def build_records():
    sections = extract_sections()
    records = []
    chunk_counter = 1

    for sec in sections:
        words = sec["content"].split()
        sub_chunks = split_with_overlap(words, MAX_WORDS_PER_CHUNK, OVERLAP_WORDS)
        for idx, chunk_text in enumerate(sub_chunks, start=1):
            enriched_text = f"{sec['chapter']} | {sec['topic']}: {chunk_text}"
            records.append(
                {
                    "_id": f"ch3_10_chunk_{chunk_counter:05d}",
                    "text": enriched_text,
                    "chapter": sec["chapter"],
                    "topic": sec["topic"],
                    "page_number": sec["page_number"],
                    "part": idx,
                }
            )
            chunk_counter += 1

    with open(OUTPUT_JSON, "w", encoding="utf-8") as f:
        json.dump(records, f, indent=2, ensure_ascii=False)

    print(f"Done! Created {len(records)} chunks from PDF pages {START_PAGE_1BASED}–{END_PAGE_1BASED}.")
    print("\n--- SAMPLE CHUNKS ---")
    for sample in records[:2]:
        print(json.dumps(sample, indent=2)[:600] + "\n...")


if __name__ == "__main__":
    build_records()