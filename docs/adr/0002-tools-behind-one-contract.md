# Every feature is a Tool that can be turned off completely

Sidekick is a host for independent tools rather than one app with settings for each feature. Every tool follows the `Tool` protocol and is registered in `ToolRegistry`. The registry decides which tools run and builds the menu, the Settings sidebar and onboarding from them. A tool that is turned off runs no code, uses no shortcuts and asks for no permissions ("off means off"). Users only grant what the tools they chose need. The cost is that a feature which could be "just a setting" still has to be shaped as a tool.
