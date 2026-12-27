using ConstraintModels
using Documenter

DocMeta.setdocmeta!(ConstraintModels, :DocTestSetup, :(using ConstraintModels); recursive=true)

makedocs(;
    modules=[ConstraintModels],
    authors="Jean-Francois Baffier",
    remotes=nothing,
    root=@__DIR__,
    sitename="ConstraintModels.jl",
    format=Documenter.HTML(;
        edit_link=nothing, repolink=nothing,
        prettyurls=get(ENV, "CI", "false") == "true",
        canonical="https://JuliaConstraints.github.io/ConstraintModels.jl",
        assets=String[],
    ),
    pages=[
        "Home" => "index.md",
        "Timetable updates" => "timetables.md",
    ],
)

if get(ENV, "CI", "false") == "true"
    deploydocs(;
        repo="github.com/JuliaConstraints/ConstraintModels.jl",
        devbranch="main",
    )
end
