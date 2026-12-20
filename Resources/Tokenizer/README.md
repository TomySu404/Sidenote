# Local context counting

OpenAI tiktoken o200k_base, MIT (see LICENSE).
https://github.com/openai/tiktoken/blob/main/tiktoken_ext/openai_public.py
https://openaipublic.blob.core.windows.net/encodings/o200k_base.tiktoken
SHA-256 of original 446a9538cb6c348e3516120d7c08b09f57c36495e2acfffe59a5bf8b0cfb1a2d

o200k.bin stores decoded tokens in consecutive rank order, each preceded by one unsigned byte giving its length. No special tokens are interpreted. ContextBudget.swift uses the o200k_base splitting pattern with Foundation's regular expressions.
