#!/usr/bin/env python3
"""
Test script for Dify document upload with Oracle vector store
"""

import os
import sys
from pathlib import Path

# Add parent directory to path
sys.path.insert(0, str(Path(__file__).parent))

from dify_upload import DifyDocumentUploader
import time

def test_upload():
    """Test document upload to Dify with Oracle vector store"""
    
    # Configuration
    API_KEY = os.environ.get('DIFY_API_KEY', 'app-your-api-key-here')
    BASE_URL = 'http://localhost/v1'  # Console API endpoint
    
    print("🚀 Dify Document Upload Test")
    print("=" * 50)
    print(f"API Endpoint: {BASE_URL}")
    print(f"Vector Store: Oracle (configured in .env)")
    print("=" * 50)
    
    # Initialize uploader
    uploader = DifyDocumentUploader(API_KEY, BASE_URL)
    
    # Step 1: List existing datasets
    print("\n📚 Listing existing datasets...")
    try:
        datasets = uploader.list_datasets()
        if datasets:
            print(f"Found {len(datasets)} datasets:")
            for ds in datasets[:3]:  # Show first 3
                print(f"  - {ds['name']} (ID: {ds['id']}) - {ds.get('document_count', 0)} docs")
        else:
            print("No datasets found")
    except Exception as e:
        print(f"Note: Could not list datasets: {e}")
    
    # Step 2: Create a new dataset
    print("\n📂 Creating new dataset for Oracle vector store...")
    dataset_name = f"Oracle Test Dataset {time.strftime('%Y%m%d-%H%M%S')}"
    
    try:
        dataset_id = uploader.create_dataset(
            name=dataset_name,
            description="Test dataset for Oracle vector store integration"
        )
        print(f"✅ Created dataset ID: {dataset_id}")
    except Exception as e:
        print(f"❌ Could not create dataset: {e}")
        print("Using a default dataset ID for testing...")
        dataset_id = "test-dataset-id"
    
    # Step 3: Upload test documents
    print("\n📄 Uploading test documents...")
    test_files = [
        "test_documents/sample1.txt",
        "test_documents/sample2.txt"
    ]
    
    for file_path in test_files:
        if os.path.exists(file_path):
            print(f"\nUploading: {file_path}")
            try:
                result = uploader.upload_document_by_file(
                    dataset_id=dataset_id,
                    file_path=file_path,
                    indexing_technique="high_quality"  # Uses vector embeddings
                )
                if result:
                    print(f"  Document ID: {result['document']['id']}")
                    print(f"  Status: {result['document'].get('indexing_status', 'processing')}")
            except Exception as e:
                print(f"  Error: {e}")
        else:
            print(f"File not found: {file_path}")
    
    # Step 4: Upload text directly
    print("\n📝 Uploading text content directly...")
    sample_text = """
    Oracle Vector Store Quick Reference
    
    Connection: Use wallet-based authentication for Oracle Autonomous Database.
    Indexing: HNSW algorithm provides fast approximate nearest neighbor search.
    Query: Supports hybrid search combining vector similarity and keyword matching.
    Performance: Optimized for millions of vectors with sub-second query times.
    """
    
    try:
        result = uploader.upload_document_by_text(
            dataset_id=dataset_id,
            name="Quick Reference Guide",
            text=sample_text
        )
        if result:
            print(f"✅ Uploaded text document: {result['document']['id']}")
    except Exception as e:
        print(f"❌ Error uploading text: {e}")
    
    # Step 5: Wait for indexing
    print("\n⏳ Waiting for vectorization to complete...")
    time.sleep(5)
    
    # Step 6: Test retrieval
    print("\n🔍 Testing vector search...")
    test_queries = [
        "How does Oracle store vectors?",
        "What is Dify's architecture?",
        "HNSW indexing performance"
    ]
    
    for query in test_queries:
        print(f"\nQuery: '{query}'")
        try:
            results = uploader.retrieve_from_dataset(
                dataset_id=dataset_id,
                query=query,
                top_k=3,
                search_method="hybrid_search"
            )
            
            if 'records' in results and results['records']:
                for i, record in enumerate(results['records'][:2], 1):
                    print(f"  Result {i}:")
                    print(f"    Score: {record.get('score', 'N/A')}")
                    print(f"    Content: {record.get('content', '')[:100]}...")
            else:
                print("  No results found")
        except Exception as e:
            print(f"  Error: {e}")
    
    print("\n" + "=" * 50)
    print("✅ Test complete!")
    print("\nNotes:")
    print("- Documents are stored in Oracle vector store")
    print("- Embeddings are generated automatically")
    print("- Use the Dify web UI to manage datasets")
    print("- Check http://localhost/datasets to view uploaded content")

if __name__ == "__main__":
    print("Starting Dify document upload test...")
    print("Make sure Dify is running (docker compose up)")
    print()
    
    # Check if API key is set
    if 'DIFY_API_KEY' not in os.environ:
        print("⚠️  Warning: DIFY_API_KEY environment variable not set")
        print("   You can get an API key from the Dify web interface:")
        print("   1. Go to http://localhost")
        print("   2. Navigate to Settings > API Keys")
        print("   3. Create a new API key")
        print("   4. Set: export DIFY_API_KEY='your-key-here'")
        print()
        print("   For testing, using placeholder key...")
    
    test_upload()