    <#accessLevel#> static var `<#name#>`: Secret {
        Secret {
            _secureKeysReport(<#accessID#>)
            return _secureKeysOpen(
                <#value#>,
                <#iv#>,
                <#tag#>,
                _sk<#index#>a,
                _sk<#index#>b
            )
        }
    }
