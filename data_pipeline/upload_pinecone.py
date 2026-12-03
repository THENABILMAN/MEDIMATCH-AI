import json
import os
import time
from dotenv import load_dotenv
from pinecone import Pinecone

load_dotenv()

API_KEY = os.getenv("PINECONE_API_KEY")
if not API_KEY:
    raise ValueError("PINECONE_API_KEY not found in .env file!")

INDEX_NAME = "clinical-symptoms-rag"
NAMESPACE = "chapters-3-to-10"
INPUT_JSON = "structured_book.json"
BATCH_SIZE = 96  # Pinecone integrated-embedding max batch limit is 96 records


def main():
    pc = Pinecone(api_key=API_KEY)

    # Create index with Pinecone integrated embeddings (llama-text-embed-v2) if it doesn't exist
    if not pc.has_index(INDEX_NAME):
        print(f"Creating index '{INDEX_NAME}' with integrated llama-text-embed-v2...")
        pc.create_index_for_model(
            name=INDEX_NAME,
            cloud="aws",
            region="us-east-1",
            embed={
                "model": "llama-text-embed-v2",
                "field_map": {"text": "text"},
            },
        )
        # Wait until index is ready
        while not pc.describe_index(INDEX_NAME).status["ready"]:
            time.sleep(2)
        print("Index is ready!")
    else:
        print(f"Using existing index '{INDEX_NAME}'.")

    index = pc.Index(INDEX_NAME)

    with open(INPUT_JSON, "r", encoding="utf-8") as f:
        records = json.load(f)

    total = len(records)
    print(f"Uploading {total} records to namespace '{NAMESPACE}'...")

    for i in range(0, total, BATCH_SIZE):
        batch = records[i : i + BATCH_SIZE]
        for attempt in range(3):
            try:
                index.upsert_records(namespace=NAMESPACE, records=batch)
                break
            except Exception as e:
                if attempt == 2:
                    raise
                print(f"Batch error ({e}), retrying in 3s...")
                time.sleep(3)

        uploaded = min(i + BATCH_SIZE, total)
        print(f"Uploaded {uploaded}/{total} records...")
        time.sleep(0.3)  # Gentle pacing for free-tier rate limits

    print("Upload complete!")


if __name__ == "__main__":
    main()