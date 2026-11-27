# DjChat - Delphi Vibecoding Plugin

BPL plugin for Delphi 12+ that integrates Ollama/OpenAI/Gigachat into IDE.

![Screenshot](Docs/Screenshots/1.1.png)

## ✨ Features

- **Chat with AI** directly in Delphi (Tools → DjChat)
- **Code analysis** of selected text or entire files
- **Context-aware** with smart conversation history summarization
- **Supports both local Ollama and OpenAI clouds**
- **Supports oauth (Gigachat)**
- **Code markdown**
- **It is free**

You may use any of free models from Ollama https://ollama.com/search, semi-free cloud models (Openrouter, Mistral etc) or exotic providers (Sber,Yandex).

## 🤔 Why This Exists

In the beginning of 2026, Delphi 12 Community Edition had no proper vibecoding support. 
Some of the free tools didn't run on my Delphi. Another didn’t maintain the context (!). Also there is no oauth support.
So I built this project to bring simple AI-assisted coding to Delphi developers.

**How it works:** The plugin connects to local Ollama or OpenAI provider.

**Local models** are free but require >8GB GPU VRAM and are slower (10-20 seconds per tiny response). For example, qwen3-coder:30b.

**Cloud models** works excellently; it doesn't work like AI agent, but just like simple chat with history and some features.

**Context management challenge:** As appeared, maintaining context is non-trivial and must be handled by the client (this plugin), not Ollama. The plugin sends the ENTIRE conversation history to the model, along with every question, occasionally compressing and summarizing context. The compression threshold depends on token limits (see Prefs):
- **4k-8k tokens** is enough for an hour-long conversation with different but very short code snippets. Sometimes it looks to stupid.
- **30k-60k tokens** is needed for large multi-page files. 40k .pas file costs ~10k tokens. Coding is appropriate.
- **128k** is for adult vebocoding (added in 2027).

## 🚀 Quick Install

1. Download `Bin/DjChat.bpl`
2. In Delphi: **Component → Install Packages → Add**
3. Select the `.bpl` file
4. Restart Delphi, find **Tools → DjChat**

## 🔧 Building from Source

1. Open `Source/DjChat.dpk`
2. Build for your Delphi version (tested in Delphi 12 CE and 13)
3. Install in Project manager

## 📖 Usage

1. Set Ollama/OpenAI URL (default: http://localhost:11434) in Prefs. Test connection.
2. Select model from dropdown (for Ollama set ctx limit exactly matched with Ollama's one)
3. Type your question or paste code and click "Ask"
4. Repeat important context if the model seems to lose track. Or clear the chat and start again.

## 📋 Version 1.2 27/11/2026

- OpenAI full API support (tested with free Mistral)
- API key store per provider
- oauth support (tested with Gigachat)
- AlisaAI/YandexGPT support
- Auto context value (Mistal only)
- bugfixes, UI improvements

## 📋 Version 1.1 25/09/2026

- code highlighting
- model statistics
- ping AI button
- bugfixes
- few UI improvements and features


## 📋 TODO / Roadmap

- [v] **Code highlighting**
- [v] **Model comments**
- [ ] **OpenRouter and another local AI provider support**
- [ ] **Smarter summarization** (more intelligent context compression)
- [ ] **Export conversations** to markdown/docs

## 🤝 Contributing

Found a bug? Want a feature? Open an Issue or PR!

## 📄 License

MIT License 
