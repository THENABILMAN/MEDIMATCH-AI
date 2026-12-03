import os
from dotenv import load_dotenv
from pinecone import Pinecone

load_dotenv()
pc = Pinecone(api_key=os.getenv("PINECONE_API_KEY"))
index = pc.Index("clinical-symptoms-rag")

query_text = "acute chest pain differential diagnosis"

results = index.search(
    namespace="chapters-3-to-10",
    query={"top_k": 10, "inputs": {"text": query_text}},
    rerank={
        "model": "bge-reranker-v2-m3",
        "top_n": 4,
        "rank_fields": ["text"],
    },
    fields=["text", "chapter", "topic", "page_number"],
)
print(f"Top 3 results for: '{query_text}'\n")
for hit in results.result.hits:
    fields = hit.fields
    print(f"Score: {hit.score:.4f} | Page: {fields.get('page_number')} | Topic: {fields.get('topic')}")
    print(fields.get("text", "")[:400] + "...\n" + "-" * 60)