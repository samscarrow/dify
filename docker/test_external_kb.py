#!/usr/bin/env python3
"""
Test client for External Knowledge Base API
Demonstrates how Dify connects to external knowledge sources
"""

import requests
import json
import sys
from typing import Dict, List, Optional

class ExternalKnowledgeClient:
    """Client for testing external knowledge base API"""
    
    def __init__(self, api_url: str, api_key: str):
        self.api_url = api_url.rstrip('/')
        self.api_key = api_key
        self.headers = {
            'Authorization': f'Bearer {api_key}',
            'Content-Type': 'application/json'
        }
    
    def test_connection(self) -> bool:
        """Test API connectivity"""
        try:
            response = requests.get(f"{self.api_url}/health")
            if response.status_code == 200:
                data = response.json()
                print(f"✅ API Status: {data['status']}")
                print(f"   Database: {'Connected' if data['database_connected'] else 'Disconnected'}")
                return True
        except Exception as e:
            print(f"❌ Connection failed: {e}")
        return False
    
    def retrieve(self, query: str, top_k: int = 5, score_threshold: float = 0.5) -> Optional[List[Dict]]:
        """
        Retrieve relevant documents from external knowledge base
        
        Args:
            query: Search query
            top_k: Number of results
            score_threshold: Minimum similarity score
        
        Returns:
            List of documents or None if error
        """
        payload = {
            'query': query,
            'top_k': top_k,
            'score_threshold': score_threshold
        }
        
        try:
            response = requests.post(
                f"{self.api_url}/retrieve",
                json=payload,
                headers=self.headers
            )
            
            if response.status_code == 200:
                return response.json().get('records', [])
            else:
                error = response.json()
                print(f"❌ Error {error.get('error_code')}: {error.get('error_msg')}")
                return None
                
        except Exception as e:
            print(f"❌ Request failed: {e}")
            return None
    
    def test_authorization(self) -> None:
        """Test different authorization scenarios"""
        print("\n🔐 Testing Authorization...")
        
        # Test 1: No authorization header
        print("  Test 1: No auth header")
        response = requests.post(f"{self.api_url}/retrieve", json={'query': 'test'})
        assert response.status_code == 401
        assert response.json()['error_code'] == 1001
        print("    ✅ Correctly rejected")
        
        # Test 2: Wrong API key
        print("  Test 2: Wrong API key")
        headers = {'Authorization': 'Bearer wrong-key'}
        response = requests.post(f"{self.api_url}/retrieve", json={'query': 'test'}, headers=headers)
        assert response.status_code == 401
        assert response.json()['error_code'] == 1002
        print("    ✅ Correctly rejected")
        
        # Test 3: Correct API key
        print("  Test 3: Correct API key")
        response = requests.post(
            f"{self.api_url}/retrieve",
            json={'query': 'test'},
            headers=self.headers
        )
        assert response.status_code == 200
        print("    ✅ Authorized successfully")

def main():
    """Run external knowledge base tests"""
    
    # Configuration
    API_URL = "http://localhost:5555"
    API_KEY = "sk-oracle-kb-test123"  # Get from running API server
    
    print("=" * 60)
    print("🧪 External Knowledge Base API Test")
    print("=" * 60)
    print(f"API URL: {API_URL}")
    print(f"API Key: {API_KEY[:20]}...")
    print("=" * 60)
    
    # Initialize client
    client = ExternalKnowledgeClient(API_URL, API_KEY)
    
    # Test connection
    print("\n📡 Testing Connection...")
    if not client.test_connection():
        print("⚠️  Make sure the external_knowledge_api.py is running")
        sys.exit(1)
    
    # Test authorization
    try:
        client.test_authorization()
    except AssertionError as e:
        print(f"❌ Authorization test failed: {e}")
    
    # Test retrieval queries
    print("\n🔍 Testing Retrieval...")
    test_queries = [
        "How does Oracle store vectors?",
        "What is HNSW indexing?",
        "Dify RAG architecture",
        "wallet authentication Oracle"
    ]
    
    for query in test_queries:
        print(f"\n📝 Query: '{query}'")
        results = client.retrieve(query, top_k=3, score_threshold=0.7)
        
        if results:
            print(f"   Found {len(results)} results:")
            for i, doc in enumerate(results, 1):
                print(f"   {i}. Score: {doc['score']:.3f}")
                print(f"      Title: {doc.get('title', 'Untitled')}")
                print(f"      Content: {doc['content'][:100]}...")
                if doc.get('metadata'):
                    print(f"      Source: {doc['metadata'].get('source', 'N/A')}")
        else:
            print("   No results found")
    
    # Configuration instructions for Dify
    print("\n" + "=" * 60)
    print("📋 Dify Configuration Instructions")
    print("=" * 60)
    
    response = requests.get(f"{API_URL}/config")
    if response.status_code == 200:
        config = response.json()
        print(f"\n1. API Endpoint: {config['api_endpoint']}")
        print(f"2. API Key: {config['api_key']}")
        print("\n3. Steps to connect in Dify:")
        for step, instruction in config['instructions'].items():
            print(f"   {step}. {instruction}")
        
        print("\n4. Capabilities:")
        for capability, enabled in config['capabilities'].items():
            status = "✅" if enabled else "❌"
            print(f"   {status} {capability.replace('_', ' ').title()}")
    
    print("\n✅ Test complete!")
    print("\nNext steps:")
    print("1. Keep external_knowledge_api.py running")
    print("2. Open Dify at http://localhost")
    print("3. Navigate to Knowledge Base > External Knowledge")
    print("4. Add the external API using the credentials above")

if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--help":
        print("Usage: python test_external_kb.py")
        print("\nTests the external knowledge base API connection")
        print("Make sure external_knowledge_api.py is running first")
    else:
        main()