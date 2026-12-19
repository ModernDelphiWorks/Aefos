object MCPServerModule: TMCPServerModule
  Height = 200
  Width = 320
  object MCPServer: TAefosMCPServer
    ServerName = 'Aefos-WebBroker-Demo'
    ServerVersion = '1.0.0'
    EndpointPath = '/mcp'
    AuthToken = 'demo-secret-token'
    TransportKind = mtkHosted
    MarshalToMainThread = False
    Left = 64
    Top = 48
  end
  object MCPToolSet: TAefosMCPToolSet
    Server = MCPServer
    Tools = <
      item
        Name = 'ping'
        Description = 'Returns pong from the hosted MCP server'
        OnExecute = MCPToolSetTools0Execute
      end
      item
        Name = 'echo'
        Description = 'Echoes the provided message'
        Params = <
          item
            Name = 'message'
            Description = 'Text to echo'
            Required = True
          end>
        OnExecute = MCPToolSetTools1Execute
      end>
    Left = 184
    Top = 48
  end
end
