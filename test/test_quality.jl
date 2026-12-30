module QualityTests

# What a good Julia package should have, apart from working.
using Embody, Test
import Aqua

# Unused or unlimited dependencies, ambiguous methods, methods added to types of others, and so on.
Aqua.test_all(Embody)

@testset "every public name has a help text" begin
    # `linearize` is another name for `linearise`, so look up what a name stands for.
    function has_help(name)
        binding = Base.Docs.aliasof(Base.Docs.Binding(Embody, name))
        return haskey(Base.Docs.meta(Embody), binding)
    end
    @test filter(!has_help, names(Embody)) == []
end

end
