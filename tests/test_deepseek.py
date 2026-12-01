#!/usr/bin/env python3

def main():
    from ollama import Client

    response = Client(host="http://localhost:11434").chat(
        model="deepseek-r1:8b",
        messages=[
            {
                "role": "user",
                "content": "Reply with a short confirmation that you are ready.",
            }
        ],
    )
    text = response.message.content.strip()
    if not text:
        raise SystemExit("DeepSeek returned an empty response.")

    print(f"DeepSeek is ready: {text}")


if __name__ == "__main__":
    main()
