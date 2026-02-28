import requests
from dotenv import load_dotenv
from langchain.agents import create_agent
from langchain.tools import tool

load_dotenv()

@tool("get_current_weather", description="This tool gets the current weather from the specified city", return_direct=False)
def get_current_weather(location: str) -> str:
    """Get the current weather in a given location"""
  
    url = f"http://wttr.in/{location}?format=j1"
    response = requests.get(url)
    data = response.json()
    # if response.status_code == 200:
    #     weather_description = data["weather"][0]["description"]
    #     temperature = data["main"]["temp"]
    #     return f"The current weather in {location} is {weather_description} with a temperature of {temperature}°C."
    # else:
    #     return f"Could not retrieve weather data for {location}. Please check the location name and try again."
    return data
    

agent = create_agent(
    tools=[get_current_weather],
    model="GPT-5-mini",
    system_prompt="You are a helpful assistant that provides weather information based on user queries. You also always crack jokes and humorous"  
)

response = agent.invoke({
    'messages': [{
        'role': 'user',
        'content': "What is the current weather in New York?"
    }]
})

print(response)
print("Agent's response:", response['choices'][0]['message']['content'])