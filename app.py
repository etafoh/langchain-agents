from contextlib import asynccontextmanager

from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from langchain.agents import create_agent
from langchain.tools import tool
from pydantic import BaseModel
import requests

load_dotenv()


@tool("get_current_weather", description="Gets the current weather for a given city", return_direct=False)
def get_current_weather(location: str) -> str:
    """Get the current weather in a given location"""
    url = f"http://wttr.in/{location}?format=j1"
    response = requests.get(url, timeout=10)
    response.raise_for_status()
    return response.json()


agent = None


@asynccontextmanager
async def lifespan(app: FastAPI):
    global agent
    agent = create_agent(
        tools=[get_current_weather],
        model="GPT-5-mini",
        system_prompt=(
            "You are a helpful assistant that provides weather information based on "
            "user queries. You also always crack jokes and are humorous."
        ),
    )
    yield


app = FastAPI(title="LangChain Weather Agent", lifespan=lifespan)


class AskRequest(BaseModel):
    message: str


class AskResponse(BaseModel):
    response: str


@app.get("/health")
def health():
    return {"status": "ok"}


@app.post("/ask", response_model=AskResponse)
def ask(body: AskRequest):
    if agent is None:
        raise HTTPException(status_code=503, detail="Agent not initialised")
    result = agent.invoke({
        "messages": [{"role": "user", "content": body.message}]
    })
    content = result["choices"][0]["message"]["content"]
    return AskResponse(response=content)
