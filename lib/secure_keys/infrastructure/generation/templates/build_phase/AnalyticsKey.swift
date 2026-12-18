    <#accessLevel#> static var `<#name#>`: String {
        _secureKeysReport(<#accessID#>)
        return _secureKeysOpen(
            <#value#>,
            <#iv#>,
            <#tag#>,
            _sk<#index#>a,
            _sk<#index#>b
        )
    }
