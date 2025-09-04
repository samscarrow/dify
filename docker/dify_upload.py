#!/usr/bin/env python3
"""
Dify Batch Document Upload Script
Uploads documents to Dify for vectorization and indexing in Oracle Vector Store

Usage:
    python dify_upload.py --api-key YOUR_API_KEY --dataset-id YOUR_DATASET_ID --files "*.pdf"
"""

import requests
import json
import os
import glob
import argparse
from pathlib import Path
import time
from typing import List, Dict, Optional

class DifyDocumentUploader:
    def __init__(self, api_key: str, base_url: str = "http://localhost/console/api"):
        self.api_key = api_key
        self.base_url = base_url.rstrip('/')
        self.headers = {
            "Authorization": f"Bearer {api_key}"
        }
    
    def create_dataset(self, name: str, description: str = "") -> str:
        """Create a new knowledge base (dataset)"""
        url = f"{self.base_url}/datasets"
        
        payload = {
            "name": name,
            "description": description,
            "permission": "only_me",  # or "all_team_members"
            "indexing_technique": "high_quality",  # Uses vector embeddings
            "embedding_model": "text-embedding-ada-002",  # OpenAI embedding model
            "embedding_model_provider": "openai",
            "retrieval_model": {
                "search_method": "hybrid_search",  # Combines semantic and keyword search
                "reranking_enable": True,
                "top_k": 10,
                "score_threshold_enabled": True,
                "score_threshold": 0.5
            }
        }
        
        response = requests.post(url, json=payload, headers=self.headers)
        response.raise_for_status()
        
        dataset = response.json()
        print(f"✅ Created dataset: {dataset['name']} (ID: {dataset['id']})")
        return dataset['id']
    
    def list_datasets(self) -> List[Dict]:
        """List all available datasets"""
        url = f"{self.base_url}/datasets"
        
        response = requests.get(url, headers=self.headers)
        response.raise_for_status()
        
        return response.json()['data']
    
    def upload_document_by_file(
        self,
        dataset_id: str,
        file_path: str,
        custom_name: Optional[str] = None,
        indexing_technique: str = "high_quality",
        process_mode: str = "automatic"
    ) -> Dict:
        """
        Upload a single document to a dataset for vectorization
        
        Args:
            dataset_id: ID of the target dataset
            file_path: Path to the file to upload
            custom_name: Optional custom name for the document
            indexing_technique: "high_quality" (vector) or "economy" (keyword)
            process_mode: "automatic" or "custom"
        """
        url = f"{self.base_url}/datasets/{dataset_id}/document/create-by-file"
        
        file_path = Path(file_path)
        if not file_path.exists():
            raise FileNotFoundError(f"File not found: {file_path}")
        
        # Prepare the processing rules
        data = {
            "name": custom_name or file_path.stem,
            "indexing_technique": indexing_technique,
            "doc_form": "text_model",  # Direct embedding
            "process_rule": {
                "mode": process_mode,
                "rules": {
                    "pre_processing_rules": [
                        {"id": "remove_extra_spaces", "enabled": True},
                        {"id": "remove_urls_emails", "enabled": True}
                    ],
                    "segmentation": {
                        "separator": "\n\n",  # Double newline for paragraph separation
                        "max_tokens": 1000    # Max tokens per chunk for vectorization
                    }
                }
            }
        }
        
        # Prepare multipart form data
        files = {
            'file': (file_path.name, open(file_path, 'rb'), self._get_mime_type(file_path)),
            'data': (None, json.dumps(data), 'text/plain')
        }
        
        response = requests.post(url, files=files, headers=self.headers)
        files['file'][1].close()  # Close the file handle
        
        if response.status_code != 200:
            print(f"❌ Failed to upload {file_path.name}: {response.text}")
            return None
        
        result = response.json()
        print(f"✅ Uploaded: {file_path.name} -> Document ID: {result['document']['id']}")
        return result
    
    def upload_document_by_text(
        self,
        dataset_id: str,
        name: str,
        text: str,
        indexing_technique: str = "high_quality"
    ) -> Dict:
        """Upload text content directly as a document"""
        url = f"{self.base_url}/datasets/{dataset_id}/document/create-by-text"
        
        payload = {
            "name": name,
            "text": text,
            "indexing_technique": indexing_technique,
            "process_rule": {
                "mode": "automatic"
            }
        }
        
        response = requests.post(
            url,
            json=payload,
            headers={**self.headers, "Content-Type": "application/json"}
        )
        
        if response.status_code != 200:
            print(f"❌ Failed to upload text document: {response.text}")
            return None
        
        result = response.json()
        print(f"✅ Uploaded text: {name} -> Document ID: {result['document']['id']}")
        return result
    
    def batch_upload_files(
        self,
        dataset_id: str,
        file_pattern: str,
        max_files: Optional[int] = None
    ) -> List[Dict]:
        """
        Batch upload multiple files matching a pattern
        
        Args:
            dataset_id: Target dataset ID
            file_pattern: Glob pattern for files (e.g., "*.pdf", "docs/*.txt")
            max_files: Maximum number of files to upload
        """
        files = glob.glob(file_pattern)[:max_files] if max_files else glob.glob(file_pattern)
        
        if not files:
            print(f"No files found matching pattern: {file_pattern}")
            return []
        
        print(f"📁 Found {len(files)} files to upload")
        results = []
        
        for i, file_path in enumerate(files, 1):
            print(f"\n[{i}/{len(files)}] Processing: {file_path}")
            result = self.upload_document_by_file(dataset_id, file_path)
            if result:
                results.append(result)
            
            # Add delay to avoid rate limiting
            if i < len(files):
                time.sleep(1)
        
        print(f"\n✅ Successfully uploaded {len(results)}/{len(files)} documents")
        return results
    
    def check_document_status(self, dataset_id: str, document_id: str) -> Dict:
        """Check the indexing status of a document"""
        url = f"{self.base_url}/datasets/{dataset_id}/documents/{document_id}"
        
        response = requests.get(url, headers=self.headers)
        response.raise_for_status()
        
        return response.json()
    
    def retrieve_from_dataset(
        self,
        dataset_id: str,
        query: str,
        top_k: int = 5,
        search_method: str = "hybrid_search"
    ) -> Dict:
        """
        Retrieve relevant chunks from the vectorized dataset
        
        Args:
            dataset_id: Dataset to search in
            query: Search query
            top_k: Number of results to return
            search_method: "hybrid_search", "semantic_search", or "keyword_search"
        """
        url = f"{self.base_url}/datasets/{dataset_id}/retrieve"
        
        payload = {
            "query": query,
            "retrieval_model": {
                "search_method": search_method,
                "reranking_enable": search_method in ["semantic_search", "hybrid_search"],
                "top_k": top_k,
                "score_threshold_enabled": True,
                "score_threshold": 0.5
            }
        }
        
        response = requests.post(
            url,
            json=payload,
            headers={**self.headers, "Content-Type": "application/json"}
        )
        
        response.raise_for_status()
        return response.json()
    
    @staticmethod
    def _get_mime_type(file_path: Path) -> str:
        """Get MIME type based on file extension"""
        ext = file_path.suffix.lower()
        mime_types = {
            '.txt': 'text/plain',
            '.pdf': 'application/pdf',
            '.doc': 'application/msword',
            '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            '.html': 'text/html',
            '.md': 'text/markdown',
            '.csv': 'text/csv',
            '.json': 'application/json',
            '.xml': 'application/xml'
        }
        return mime_types.get(ext, 'application/octet-stream')


def main():
    parser = argparse.ArgumentParser(description='Upload documents to Dify for vectorization')
    parser.add_argument('--api-key', required=True, help='Dify API key')
    parser.add_argument('--base-url', default='http://localhost/console/api', help='Dify API base URL')
    parser.add_argument('--dataset-id', help='Dataset ID (create new if not provided)')
    parser.add_argument('--dataset-name', help='Name for new dataset')
    parser.add_argument('--files', help='File pattern to upload (e.g., "*.pdf")')
    parser.add_argument('--text', help='Text content to upload directly')
    parser.add_argument('--text-name', help='Name for text document')
    parser.add_argument('--query', help='Query to test retrieval after upload')
    parser.add_argument('--list', action='store_true', help='List available datasets')
    
    args = parser.parse_args()
    
    # Initialize uploader
    uploader = DifyDocumentUploader(args.api_key, args.base_url)
    
    # List datasets
    if args.list:
        datasets = uploader.list_datasets()
        print("\n📚 Available Datasets:")
        for ds in datasets:
            print(f"  - {ds['name']} (ID: {ds['id']}) - {ds['document_count']} docs")
        return
    
    # Create or use existing dataset
    dataset_id = args.dataset_id
    if not dataset_id:
        if not args.dataset_name:
            print("Error: Either --dataset-id or --dataset-name required")
            return
        dataset_id = uploader.create_dataset(
            args.dataset_name,
            f"Created via API at {time.strftime('%Y-%m-%d %H:%M:%S')}"
        )
    
    # Upload files
    if args.files:
        results = uploader.batch_upload_files(dataset_id, args.files)
        
        # Wait for indexing to complete
        if results:
            print("\n⏳ Waiting for vectorization to complete...")
            time.sleep(5)
            
            for result in results[:3]:  # Check first 3 documents
                doc_id = result['document']['id']
                status = uploader.check_document_status(dataset_id, doc_id)
                print(f"  Document {doc_id}: {status.get('indexing_status', 'unknown')}")
    
    # Upload text directly
    if args.text and args.text_name:
        uploader.upload_document_by_text(dataset_id, args.text_name, args.text)
    
    # Test retrieval
    if args.query:
        print(f"\n🔍 Testing retrieval with query: '{args.query}'")
        results = uploader.retrieve_from_dataset(dataset_id, args.query, top_k=3)
        
        if 'records' in results:
            print(f"Found {len(results['records'])} relevant chunks:")
            for i, record in enumerate(results['records'], 1):
                print(f"\n--- Result {i} ---")
                print(f"Score: {record.get('score', 'N/A')}")
                print(f"Content: {record.get('content', '')[:200]}...")
        else:
            print("No results found")


if __name__ == "__main__":
    main()