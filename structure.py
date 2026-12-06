import re
import json
import hashlib
from pathlib import Path

import fitz  # PyMuPDF
from tqdm import tqdm


# ==========================================
# CONFIGURATION
# ==========================================

PDF_PATH = Path("book/where_there_is_no_doctor.pdf")

OUTPUT_PATH = Path("data/medical_book_chunks.jsonl")

BOOK_TITLE = "Where There Is No Doctor"

BOOK_AUTHOR = "David Werner"

# Approximate chunk size in words
CHUNK_SIZE = 600

# Number of overlapping words
CHUNK_OVERLAP = 100

# A chunk should contain at least this many words
MIN_CHUNK_WORDS = 50


# ==========================================
# TEXT CLEANING
# ==========================================

def clean_text(text):
    """
    Clean extracted PDF text without removing
    important medical information.
    """

    # Normalize whitespace
    text = text.replace("\x00", " ")
    text = text.replace("\u00a0", " ")

    # Fix words broken across lines by PDF extraction
    text = re.sub(r"(?<=\w)-\s*\n\s*(?=\w)", "", text)

    # Normalize line breaks
    text = re.sub(r"\r\n?", "\n", text)

    # Remove excessive spaces
    text = re.sub(r"[ \t]+", " ", text)

    # Remove excessive blank lines
    text = re.sub(r"\n{3,}", "\n\n", text)

    return text.strip()


# ==========================================
# HEADING DETECTION
# ==========================================

def detect_heading(text):
    """
    Identify likely chapter and section headings.

    This is a heuristic. It does not guarantee
    perfect heading detection for every PDF.
    """

    text = text.strip()

    if not text:
        return None

    # Example: CHAPTER 12
    if re.match(r"(?i)^chapter\s+\d+", text):
        return text

    # Example: Chapter 12: Common Diseases
    if re.match(r"(?i)^chapter\s+\d+\s*[:\-]", text):
        return text

    # Example: 12. Common Diseases
    if re.match(r"^\d{1,2}\.\s+[A-Z]", text):
        return text

    # Example: COMMON DISEASES
    # Ignore long paragraphs and sentences
    if (
        len(text.split()) <= 12
        and text.isupper()
        and len(text) >= 4
    ):
        return text

    return None


# ==========================================
# PDF EXTRACTION
# ==========================================

def extract_pages(pdf_path):
    """
    Extract text from each PDF page.

    Returns a list of dictionaries containing
    page number and extracted text.
    """

    if not pdf_path.exists():
        raise FileNotFoundError(
            f"PDF not found: {pdf_path}"
        )

    document = fitz.open(pdf_path)

    pages = []

    print(f"Total PDF pages: {len(document)}")

    for page_number, page in enumerate(
        tqdm(document, desc="Extracting pages"),
        start=1
    ):
        text = page.get_text("text")

        text = clean_text(text)

        if text:
            pages.append({
                "page_number": page_number,
                "text": text
            })

    document.close()

    return pages


# ==========================================
# WORD-BASED CHUNKING
# ==========================================

def split_into_chunks(pages):
    """
    Split the book into overlapping chunks.

    Each chunk retains its page range and
    the most recently detected heading.
    """

    chunks = []

    current_words = []
    current_pages = []

    current_heading = "Unknown Section"

    def save_chunk():
        """
        Save the current chunk with metadata.
        """

        nonlocal current_words
        nonlocal current_pages

        if not current_words:
            return

        content = " ".join(current_words).strip()

        if len(content.split()) < MIN_CHUNK_WORDS:
            return

        page_start = min(current_pages)
        page_end = max(current_pages)

        # Create a stable ID based on content and location
        raw_id = (
            f"{BOOK_TITLE}|"
            f"{page_start}|"
            f"{page_end}|"
            f"{content}"
        )

        chunk_id = hashlib.sha256(
            raw_id.encode("utf-8")
        ).hexdigest()[:32]

        chunks.append({
            "id": chunk_id,

            "text": content,

            "metadata": {
                "book_title": BOOK_TITLE,
                "author": BOOK_AUTHOR,
                "chapter": current_heading,
                "page_start": page_start,
                "page_end": page_end,
                "source": PDF_PATH.name
            }
        })

    for page in pages:

        page_number = page["page_number"]

        # Split into paragraphs
        paragraphs = re.split(
            r"\n\s*\n",
            page["text"]
        )

        for paragraph in paragraphs:

            paragraph = paragraph.strip()

            if not paragraph:
                continue

            heading = detect_heading(paragraph)

            if heading:
                current_heading = heading

            paragraph_words = paragraph.split()

            # Add the paragraph word by word
            for word in paragraph_words:

                current_words.append(word)
                current_pages.append(page_number)

                # Save when the chunk reaches target size
                if len(current_words) >= CHUNK_SIZE:

                    save_chunk()

                    # Retain overlap for the next chunk
                    current_words = current_words[
                        CHUNK_SIZE - CHUNK_OVERLAP:
                    ]

                    current_pages = current_pages[
                        CHUNK_SIZE - CHUNK_OVERLAP:
                    ]

    # Save remaining text
    save_chunk()

    return chunks


# ==========================================
# SAVE STRUCTURED DATA
# ==========================================

def save_jsonl(chunks, output_path):
    """
    Save chunks in JSON Lines format.

    One JSON object per line.
    """

    output_path.parent.mkdir(
        parents=True,
        exist_ok=True
    )

    with open(
        output_path,
        "w",
        encoding="utf-8"
    ) as file:

        for chunk in chunks:

            file.write(
                json.dumps(
                    chunk,
                    ensure_ascii=False
                ) + "\n"
            )

    print(f"\nSaved {len(chunks)} chunks.")

    print(f"Output: {output_path}")


# ==========================================
# MAIN
# ==========================================

def main():

    print("Starting PDF processing...")

    pages = extract_pages(PDF_PATH)

    if not pages:
        raise ValueError(
            "No text was extracted from the PDF. "
            "The PDF may require OCR."
        )

    print(f"Extracted text from {len(pages)} pages.")

    chunks = split_into_chunks(pages)

    save_jsonl(chunks, OUTPUT_PATH)

    print("\nProcessing completed successfully.")


if __name__ == "__main__":
    main()